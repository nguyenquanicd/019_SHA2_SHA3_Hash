/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Opus 5.6 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-12-25
 * Description  : Clear control of the FIFO of one context (DEC-021). A clear request resets the
 *                pointers of the library FIFO. With PARA_ZERO = 1 the words that were written
 *                since the last clear are then overwritten with zero through the write port, and
 *                the pointers are reset again. The pointers start at 0 after a pointer reset, so
 *                the overwritten entries are exactly the entries that were written. The first
 *                clear after i_rst_n_core overwrites every entry, because the reset leaves the
 *                words of a broken-off message in the storage. The FIFO is blocked (full and
 *                empty) until the sequence ends; a clear request that comes meanwhile needs no
 *                action, because no word can enter a blocked FIFO.
 *                Decisions: DEC-015, DEC-021.
 */
`timescale 1ns/1ps

module m_vlsit_sha_fifo_clr #(
  // Parameter Description: depth of the FIFO.
  // Parameter values: power of 2 from 4 to 1024; default is 64.
  // Parameter unit: word
  parameter logic [31:0] PARA_FIFO_DEPTH = 64,
  // Parameter Description: 1 = overwrite the used entries with zero, 0 = reset the pointers only.
  // Parameter values: 0 or 1; default is 1.
  // Parameter unit: flag
  parameter logic [31:0] PARA_ZERO = 1,
  localparam logic [31:0] LPARA_CNT_W = $clog2(PARA_FIFO_DEPTH + 1)
) (
  // Clock and reset
  input  wire  i_clk_core,
  input  wire  i_rst_n_core,

  // Clear request (one cycle) and accepted push of a word
  input  wire  i_clr,
  input  wire  i_push_ok,

  // Library FIFO: busy flag of its software reset, software reset and write of a zero word
  input  wire  i_lib_busy,
  output logic o_rst_n_sw,
  output logic o_fill_en,

  // The FIFO takes no push and gives no pop
  output logic o_blk
);

  // FSM states: IDLE is normal operation, RST waits for the end of the pointer reset of the
  // library FIFO, FILL writes one zero word per cycle, AGAIN requests the second pointer reset.
  typedef enum logic [1:0] {
    ENUM_ST_IDLE  = 2'b00,
    ENUM_ST_RST   = 2'b01,
    ENUM_ST_FILL  = 2'b10,
    ENUM_ST_AGAIN = 2'b11
  } clr_state_type_def;

  // Internal signal declarations
  clr_state_type_def reg_fsm_clr_current_state;
  clr_state_type_def w_fsm_clr_nxt_state;
  logic              w_used;
  logic              w_last;

  // Next state and outputs. The clear request passes to the library FIFO only in IDLE. The fill
  // is skipped when no entry holds a word.
  always_comb begin : p_com_fsm_clr_nxt
    w_fsm_clr_nxt_state = reg_fsm_clr_current_state;
    o_rst_n_sw = 1'b1;
    o_fill_en  = 1'b0;
    o_blk      = 1'b1;
    case (reg_fsm_clr_current_state)
      ENUM_ST_IDLE: begin
        o_blk      = 1'b0;
        o_rst_n_sw = ~i_clr;
        if (i_clr)
          w_fsm_clr_nxt_state = ENUM_ST_RST;
      end
      ENUM_ST_RST: begin
        if (!i_lib_busy && w_used)
          w_fsm_clr_nxt_state = ENUM_ST_FILL;
        else if (!i_lib_busy)
          w_fsm_clr_nxt_state = ENUM_ST_IDLE;
      end
      ENUM_ST_FILL: begin
        o_fill_en = 1'b1;
        if (w_last)
          w_fsm_clr_nxt_state = ENUM_ST_AGAIN;
      end
      ENUM_ST_AGAIN: begin
        o_rst_n_sw = 1'b0;
        w_fsm_clr_nxt_state = ENUM_ST_RST;
      end
      default: w_fsm_clr_nxt_state = ENUM_ST_IDLE;
    endcase
  end

  // Current state: control state, reset to IDLE.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_fsm_clr
    if (!i_rst_n_core)
      reg_fsm_clr_current_state <= ENUM_ST_IDLE;
    else
      reg_fsm_clr_current_state <= w_fsm_clr_nxt_state;
  end

  if (PARA_ZERO != 32'd0) begin : gen_cnt
    // Number of entries that can hold a word: every entry after a reset, because the reset does
    // not touch the storage, and the entries written since the last clear after that.
    logic [LPARA_CNT_W-1:0] reg_cnt;

    // Entry counter: up with each accepted push until every entry is used, down with each zero
    // word. It is 0 at the second pointer reset. Control state, reset to the depth.
    always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_cnt
      if (!i_rst_n_core)
        reg_cnt <= LPARA_CNT_W'(PARA_FIFO_DEPTH);
      else if (o_fill_en)
        reg_cnt <= reg_cnt - 1'b1;
      else if (i_push_ok && (reg_cnt != LPARA_CNT_W'(PARA_FIFO_DEPTH)))
        reg_cnt <= reg_cnt + 1'b1;
    end

    // Decode of the counter: an entry is used, and the last zero word is written.
    assign w_used = (reg_cnt != '0);
    assign w_last = (reg_cnt == LPARA_CNT_W'(1));
  end else begin : gen_no_cnt
    // Without zeroing no entry is overwritten.
    logic w_unused_push;
    assign w_used = 1'b0;
    assign w_last = 1'b1;
    assign w_unused_push = i_push_ok;
  end

endmodule
