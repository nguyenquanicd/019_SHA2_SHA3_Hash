/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Opus 5.6 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-12-25
 * Description  : Compare vector of the context sequencer (DEC-045). It joins all outputs of one
 *                sequencer into one vector. An output without a meaning in a cycle (the address
 *                and data of an inactive strobe, the counters of a free context) is zero here:
 *                it may come from a register without reset and differ between the sequencer and
 *                its duplicate without a fault.
 */
`timescale 1ns/1ps

module m_vlsit_sha_seq_sig #(
  // Parameter Description: number of contexts.
  // Parameter values: 1 to 16; default is 1.
  // Parameter unit: contexts
  parameter logic [31:0] PARA_CTX_N = 1,
  // Parameter Description: width of the hash state.
  // Parameter values: 256, 512, 1600 or 3200; default is 256.
  // Parameter unit: bits
  parameter logic [31:0] PARA_STW = 256,
  localparam logic [31:0] LPARA_CTX_W = (PARA_CTX_N > 1) ? $clog2(PARA_CTX_N) : 1,
  localparam logic [31:0] LPARA_SQW = 32'd1442 + 8 * PARA_CTX_N + 5 * LPARA_CTX_W + 2 * PARA_STW
) (
  // Outputs of one sequencer
  input  wire                        i_ack_init,
  input  wire                        i_ack_final,
  input  wire                        i_ack_abort,
  input  wire                        i_ack_srst,
  input  wire                        i_ack_clear,
  input  wire                        i_ack_seed,
  input  wire                        i_sts_busy,
  input  wire                        i_sts_idle,
  input  wire                        i_sts_ready,
  input  wire                        i_out_act,
  input  wire  [3:0]                 i_sts_cstate,
  input  wire  [31:0]                i_blk_cnt,
  input  wire  [31:0]                i_byte_cnt,
  input  wire  [PARA_CTX_N-1:0]      i_ev_cdone,
  input  wire                        i_ev_cfg,
  input  wire                        i_ev_len,
  input  wire  [LPARA_CTX_W-1:0]     i_len_ctx,
  input  wire  [PARA_CTX_N-1:0]      i_ctx_abs,
  input  wire                        i_in_pop_en,
  input  wire  [LPARA_CTX_W-1:0]     i_in_pop_ctx,
  input  wire  [PARA_CTX_N-1:0]      i_clr_ctx,
  input  wire                        i_dma_clr,
  input  wire                        i_dma_cclr,
  input  wire  [PARA_CTX_N-1:0]      i_push_flag,
  input  wire  [PARA_CTX_N-1:0][3:0] i_ctx_alg,
  input  wire                        i_wra_en,
  input  wire  [LPARA_CTX_W-1:0]     i_wra_ctx,
  input  wire  [PARA_STW-1:0]        i_wra_data,
  input  wire                        i_wrb_en,
  input  wire  [LPARA_CTX_W-1:0]     i_wrb_ctx,
  input  wire  [PARA_STW-1:0]        i_wrb_data,
  input  wire  [LPARA_CTX_W-1:0]     i_rd0_ctx,
  input  wire                        i_c256_start,
  input  wire                        i_c256_clr,
  input  wire                        i_c512_start,
  input  wire                        i_c512_clr,
  input  wire                        i_kec_start,
  input  wire                        i_kec_clr,
  input  wire  [1343:0]              i_core_blk,
  input  wire                        i_be_done,
  input  wire                        i_pass_first,
  input  wire                        i_pass_second,
  input  wire                        i_par_chk,
  input  wire                        i_seed_load,
  input  wire                        i_ev_ent,
  input  wire                        i_mask_en,

  // Compare vector
  output logic [LPARA_SQW-1:0]       o_sig
);

  // Internal signal declarations
  logic                       w_start;
  logic [PARA_CTX_N-1:0][3:0] w_alg;

  // Qualification and the order of the vector; the state of the selected context is bit 0 upwards.
  always_comb begin : p_com_sig
    w_start = i_c256_start | i_c512_start | i_kec_start;
    w_alg   = '0;
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (i_push_flag[idx])
        w_alg[idx] = i_ctx_alg[idx];
    end
    o_sig = {
      (i_mask_en & i_sts_busy),
      i_ev_ent,
      i_seed_load,
      i_par_chk,
      (i_pass_second & i_be_done),
      (i_pass_first & i_be_done),
      i_be_done,
      (w_start ? i_core_blk : 1344'b0),
      i_kec_clr,
      i_kec_start,
      i_c512_clr,
      i_c512_start,
      i_c256_clr,
      i_c256_start,
      (i_par_chk ? i_rd0_ctx : LPARA_CTX_W'(0)),
      (i_wrb_en ? i_wrb_data : PARA_STW'(0)),
      (i_wrb_en ? i_wrb_ctx : LPARA_CTX_W'(0)),
      i_wrb_en,
      (i_wra_en ? i_wra_data : PARA_STW'(0)),
      (i_wra_en ? i_wra_ctx : LPARA_CTX_W'(0)),
      i_wra_en,
      w_alg,
      i_push_flag,
      i_dma_cclr,
      i_dma_clr,
      i_clr_ctx,
      (i_in_pop_en ? i_in_pop_ctx : LPARA_CTX_W'(0)),
      i_in_pop_en,
      i_ctx_abs,
      (i_ev_len ? i_len_ctx : LPARA_CTX_W'(0)),
      i_ev_len,
      i_ev_cfg,
      i_ev_cdone,
      ((i_sts_cstate != 4'd0) ? i_byte_cnt : 32'b0),
      ((i_sts_cstate != 4'd0) ? i_blk_cnt : 32'b0),
      i_out_act,
      i_sts_ready,
      i_sts_idle,
      i_sts_busy,
      i_ack_seed,
      i_ack_clear,
      i_ack_srst,
      i_ack_abort,
      i_ack_final,
      i_ack_init,
      i_sts_cstate
    };
  end

endmodule
