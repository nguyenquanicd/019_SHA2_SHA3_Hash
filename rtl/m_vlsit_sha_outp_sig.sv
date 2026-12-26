/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Opus 5.6 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-12-26
 * Description  : Compare vector of the digest selection (DEC-051). It joins all outputs of one
 *                digest selection into one vector. An output without a meaning in a cycle is zero
 *                here, because it may then differ from that of the duplicate without a fault.
 */
`timescale 1ns/1ps

module m_vlsit_sha_outp_sig #(
  // Parameter Description: number of contexts.
  // Parameter values: 1 to 16; default is 1.
  // Parameter unit: contexts
  parameter logic [31:0] PARA_CTX_N = 1,
  // Parameter Description: width of the AXI4 data bus.
  // Parameter values: 32, 64, 128; default is 64.
  // Parameter unit: bits
  parameter logic [31:0] PARA_AXI_DW = 64,
  localparam logic [31:0] LPARA_CTX_W = (PARA_CTX_N > 1) ? $clog2(PARA_CTX_N) : 1,
  localparam logic [31:0] LPARA_OPW = 32'd3 + 4 * LPARA_CTX_W + PARA_AXI_DW
) (
  // Outputs of one digest selection
  input  wire  [LPARA_CTX_W-1:0] i_rd_ctx,
  input  wire                    i_push_en,
  input  wire  [LPARA_CTX_W-1:0] i_push_ctx,
  input  wire  [PARA_AXI_DW-1:0] i_push_data,
  input  wire                    i_done_ev,
  input  wire  [LPARA_CTX_W-1:0] i_done_ctx,
  input  wire                    i_perm_ev,
  input  wire  [LPARA_CTX_W-1:0] i_perm_ctx,

  // Compare vector
  output logic [LPARA_OPW-1:0]   o_sig
);

  // Join of all outputs; an output without a meaning in this cycle is zero.
  assign o_sig = {i_push_en, i_done_ev, i_perm_ev, i_rd_ctx, i_push_ctx & {LPARA_CTX_W{i_push_en}},
                  i_done_ctx & {LPARA_CTX_W{i_done_ev}}, i_perm_ctx & {LPARA_CTX_W{i_perm_ev}},
                  i_push_data & {PARA_AXI_DW{i_push_en}}};

endmodule
