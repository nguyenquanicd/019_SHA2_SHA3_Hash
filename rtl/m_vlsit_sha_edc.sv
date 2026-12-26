/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Opus 5.6 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-12-26
 * Description  : Check bits of the error detecting code of the FIFOs and of the context memory
 *                (DEC-050). Each 32-bit lane has 7 check bits. Every data bit is part of exactly
 *                3 check bits and no two data bits have the same 3, so each error of 1, 2 or 3
 *                bits in the 39 bits of a lane gives a wrong code. The code only detects; nothing
 *                is corrected. A 7-bit tag of the lane is added to the check bits: it holds the
 *                order number or the address of the word, so a right word from a wrong place has a
 *                wrong code too. The tag is stored only in this form.
 *                Decisions: DEC-050.
 */
`timescale 1ns/1ps

module m_vlsit_sha_edc #(
  // Parameter Description: width of the data word.
  // Parameter values: multiple of 32 from 32 to 3200; default is 32.
  // Parameter unit: bit
  parameter logic [31:0] PARA_DATA_W = 32,
  localparam logic [31:0] LPARA_LANE = PARA_DATA_W / 32,
  localparam logic [31:0] LPARA_CHK_W = 7 * LPARA_LANE,
  localparam logic [31:0] LPARA_MASK0 = 32'h0000_1FFF,
  localparam logic [31:0] LPARA_MASK1 = 32'h007F_E007,
  localparam logic [31:0] LPARA_MASK2 = 32'h1F81_E078,
  localparam logic [31:0] LPARA_MASK3 = 32'hE38E_2388,
  localparam logic [31:0] LPARA_MASK4 = 32'h6CB2_4C91,
  localparam logic [31:0] LPARA_MASK5 = 32'hB554_9522,
  localparam logic [31:0] LPARA_MASK6 = 32'hDA69_1A44
) (
  // Data word and tag of each lane
  input  wire  [PARA_DATA_W-1:0] i_data,
  input  wire  [LPARA_CHK_W-1:0] i_tag,

  // Check bits of each lane
  output logic [LPARA_CHK_W-1:0] o_chk
);

  logic [6:0][31:0] w_mask;

  // Data bits of a lane that belong to each check bit.
  assign w_mask = {LPARA_MASK6, LPARA_MASK5, LPARA_MASK4, LPARA_MASK3, LPARA_MASK2, LPARA_MASK1,
                   LPARA_MASK0};

  // Each check bit is the XOR of the data bits of its mask and of its tag bit.
  always_comb begin : p_com_chk
    o_chk = '0;
    for (int lane = 0; lane < LPARA_LANE; lane++) begin
      for (int idx = 0; idx < 7; idx++)
        o_chk[7*lane + idx] = (^(i_data[32*lane +: 32] & w_mask[idx])) ^ i_tag[7*lane + idx];
    end
  end

endmodule
