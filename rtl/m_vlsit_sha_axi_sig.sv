/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Opus 5.6 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-12-26
 * Description  : Compare vector of the AXI4 subordinate (DEC-053). It joins the bus outputs and
 *                the FIFO requests of one subordinate into one vector. Identifiers, data and
 *                responses are zero while they are not valid, because they may then differ
 *                without a fault.
 */
`timescale 1ns/1ps

module m_vlsit_sha_axi_sig #(
  // Parameter Description: number of contexts.
  // Parameter values: 1 to 16; default is 1.
  // Parameter unit: contexts
  parameter logic [31:0] PARA_CTX_N = 1,
  // Parameter Description: width of the AXI4 data bus.
  // Parameter values: 32, 64, 128; default is 64.
  // Parameter unit: bits
  parameter logic [31:0] PARA_AXI_DW = 64,
  // Parameter Description: width of the AXI4 identifiers.
  // Parameter values: 1 to 16; default is 4.
  // Parameter unit: bits
  parameter logic [31:0] PARA_AXI_IDW = 4,
  localparam logic [31:0] LPARA_CTX_W = (PARA_CTX_N > 1) ? $clog2(PARA_CTX_N) : 1,
  localparam logic [31:0] LPARA_AXW = 32'd16 + 2 * LPARA_CTX_W + 2 * PARA_AXI_IDW + 2 * PARA_AXI_DW
) (
  // Outputs of one AXI4 subordinate
  input  wire                     i_awready,
  input  wire                     i_wready,
  input  wire                     i_bvalid,
  input  wire                     i_arready,
  input  wire                     i_rvalid,
  input  wire                     i_push_en,
  input  wire                     i_pop_en,
  input  wire                     i_beat,
  input  wire                     i_ev_ovf,
  input  wire                     i_ev_udf,
  input  wire                     i_ev_axi,
  input  wire  [PARA_AXI_IDW-1:0] i_bid,
  input  wire  [1:0]              i_bresp,
  input  wire  [PARA_AXI_IDW-1:0] i_rid,
  input  wire  [1:0]              i_rresp,
  input  wire                     i_rlast,
  input  wire  [PARA_AXI_DW-1:0]  i_rdata,
  input  wire  [LPARA_CTX_W-1:0]  i_push_ctx,
  input  wire  [PARA_AXI_DW-1:0]  i_push_data,
  input  wire  [LPARA_CTX_W-1:0]  i_pop_ctx,

  // Compare vector
  output logic [LPARA_AXW-1:0]    o_sig
);

  // Join of all outputs; an output without a meaning in this cycle is zero.
  assign o_sig = {i_awready, i_wready, i_bvalid, i_arready, i_rvalid, i_push_en, i_pop_en, i_beat,
                  i_ev_ovf, i_ev_udf, i_ev_axi,
                  i_bid & {PARA_AXI_IDW{i_bvalid}}, i_bresp & {2{i_bvalid}},
                  i_rid & {PARA_AXI_IDW{i_rvalid}}, i_rresp & {2{i_rvalid}}, i_rlast & i_rvalid,
                  i_rdata & {PARA_AXI_DW{i_rvalid}},
                  i_push_ctx & {LPARA_CTX_W{i_push_en}}, i_push_data & {PARA_AXI_DW{i_push_en}}, i_pop_ctx};

endmodule
