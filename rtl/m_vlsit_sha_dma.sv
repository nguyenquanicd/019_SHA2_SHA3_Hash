/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Sonnet 5.5 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-11-09
 * Description  : External DMA handshake (6.3, REQ-IF-004). Input channel: a request is raised when
 *                the selected context accepts message words and its input FIFO has room for one
 *                burst beyond the words already promised by earlier bursts. Output channel: a
 *                request is raised when the output FIFO of the selected context holds one burst
 *                beyond the words already promised, or when the burst timer expires with fewer
 *                words (the burst is then read with zero padding, sha_dvld.words gives the valid
 *                count, and the timeout event is raised). Each channel follows the four-phase
 *                order: request up, acknowledge up, request down, acknowledge down. The module is
 *                built only when PARA_DMA = 1. A request that is not acknowledged is withdrawn when
 *                its condition no longer holds (DEC-031); a new one waits for a low acknowledge.
 *                A burst belongs to the context that was selected when its request was raised; its
 *                words, beats and padding count for that context only (DEC-055). While a burst of
 *                one context is open, no request is raised for another context on that channel
 *                (DEC-057). Abort and clear empty only the bursts of their own context. A short
 *                burst gives exactly the words that were counted at its acknowledge, then zero
 *                words; no request is raised until it is read (DEC-059).
 *                The input channel takes bursts up to its FIFO depth, the output channel up to
 *                256 words (DEC-065).
 *                Decisions: DEC-014, DEC-022, DEC-055, DEC-057, DEC-059, DEC-065.
 */
`timescale 1ns/1ps

module m_vlsit_sha_dma #(
  // Parameter Description: depth of the input FIFO of one context.
  // Parameter values: power of 2 from 4 to 1024; default is 64.
  // Parameter unit: word
  parameter logic [31:0] PARA_IN_DEPTH = 64,
  // Parameter Description: depth of the output FIFO of one context.
  // Parameter values: power of 2 from 4 to 1024; default is 32.
  // Parameter unit: word
  parameter logic [31:0] PARA_OUT_DEPTH = 32,
  // Parameter Description: number of contexts.
  // Parameter values: 1 to 16; default is 1.
  // Parameter unit: count
  parameter logic [31:0] PARA_CTX_N = 1,
  localparam logic [31:0] LPARA_CTX_W = (PARA_CTX_N > 1) ? $clog2(PARA_CTX_N) : 1,
  localparam logic [31:0] LPARA_BURST_MAX = 32'd256
) (
  // Clock and reset
  input  wire                    i_clk_core,
  input  wire                    i_rst_n_core,

  // Configuration from the CSR block, clear of everything and clear of the selected context
  input  wire                    i_en,
  input  wire  [8:0]             i_burst,
  input  wire  [15:0]            i_tmo,
  input  wire                    i_clr,
  input  wire                    i_cclr,

  // Selected context: its number and the state of its FIFOs
  input  wire  [LPARA_CTX_W-1:0] i_ctx,
  input  wire                    i_in_abs,
  input  wire  [15:0]            i_in_lvl,
  input  wire                    i_out_act,
  input  wire  [15:0]            i_out_lvl,

  // Message words of any context: contexts that absorb, pushed word and its context
  input  wire  [PARA_CTX_N-1:0]  i_ctx_abs,
  input  wire                    i_in_push_en,
  input  wire  [LPARA_CTX_W-1:0] i_in_push_ctx,

  // Digest reads of any context: popped word, accepted beat and the context being read
  input  wire                    i_out_pop_en,
  input  wire                    i_out_beat,
  input  wire  [LPARA_CTX_W-1:0] i_out_pop_ctx,

  // Handshake with the DMA controller
  output logic                   o_in_req,
  input  wire                    i_in_ack,
  output logic                   o_out_req,
  input  wire                    i_out_ack,

  // Status and events
  output logic                   o_act,
  output logic [8:0]             o_dvld,
  output logic                   o_pad_ok,
  output logic                   o_pad_end,
  output logic [LPARA_CTX_W-1:0] o_pad_ctx,
  output logic                   o_ev_tmo,
  output logic                   o_ev_cfg
);

  // Channel FSM state type: an enum with the three states of the four-phase handshake. Encoding
  // 3 recovers to idle.
  typedef enum logic [1:0] {
    ENUM_ST_IDLE = 2'b00,
    ENUM_ST_REQ  = 2'b01,
    ENUM_ST_LOW  = 2'b10
  } ch_state_type_def;

  // Internal signal declarations
  ch_state_type_def reg_fsm_in_current_state;
  ch_state_type_def w_fsm_in_nxt_state;
  ch_state_type_def reg_fsm_out_current_state;
  ch_state_type_def w_fsm_out_nxt_state;

  logic [31:0] reg_pend_in;
  logic [31:0] reg_pend_out;
  logic [31:0] reg_left;
  logic [15:0] reg_tmo_cnt;
  logic [15:0] reg_lvl_prev;
  logic        reg_pad;
  logic        reg_bad_prev;
  logic [8:0]  reg_dvld;
  logic        reg_mode_tmo;
  logic [LPARA_CTX_W-1:0] reg_own_ctx;
  logic [LPARA_CTX_W-1:0] reg_in_ctx;
  logic        w_out_own;
  logic        w_out_same;
  logic        w_out_free;
  logic        w_out_raise;
  logic        w_out_clr;
  logic        w_in_same;
  logic        w_in_free;
  logic        w_in_raise;
  logic        w_in_clr;
  logic        w_in_own_abs;
  logic        w_in_own_push;
  logic [31:0] w_ack_words;

  logic        w_in_ok;
  logic        w_out_ok;
  logic        w_bad;
  logic        w_in_cond;
  logic        w_out_cond_full;
  logic        w_out_cond_tmo;
  logic        w_out_cond;
  logic        w_out_keep;
  logic [31:0] w_prom_in;
  logic        w_out_stuck;
  logic [31:0] w_left_avail;
  logic [31:0] w_tmo_words;
  logic [31:0] w_burst32;
  logic [31:0] w_free;
  logic [31:0] w_avail;
  logic [31:0] w_pend_in_nxt;
  logic [31:0] w_pend_out_nxt;
  logic [31:0] w_left_nxt;
  logic [15:0] w_tmo_cnt_nxt;
  logic        w_in_ack_ev;
  logic        w_out_ack_ev;

  // Request conditions. The burst is legal when it is 1 to 256 words and fits in the input FIFO.
  // The free room and the available words are counted beyond the words promised to the DMA. A
  // burst above the output FIFO depth can never be requested without the burst timer: it is
  // reported as a configuration error when a digest waits for it. A raised output request holds
  // while words are left. A channel with an open burst serves only the context of that burst, and
  // no output request follows a short burst until all its beats are read.
  always_comb begin : p_com_cond
    w_burst32  = {23'b0, i_burst};
    w_out_ok   = (i_burst != 9'd0) & (w_burst32 <= LPARA_BURST_MAX);
    w_in_ok    = w_out_ok & (w_burst32 <= PARA_IN_DEPTH);
    w_out_stuck = i_out_act & (i_tmo == 16'd0) & (w_burst32 > PARA_OUT_DEPTH);
    w_bad      = i_en & (~w_out_ok | (i_in_abs & ~w_in_ok) | w_out_stuck);
    w_free     = PARA_IN_DEPTH - {16'b0, i_in_lvl};
    w_avail    = {16'b0, i_out_lvl};
    w_in_same  = (i_ctx == reg_in_ctx);
    w_in_free  = w_in_same | (reg_pend_in == 32'd0);
    w_out_same = (i_ctx == reg_own_ctx);
    w_out_free = (w_out_same & ~reg_pad) | ((reg_left == 32'd0) & (reg_pend_out == 32'd0));
    w_in_cond  = i_en & w_in_ok & i_in_abs & w_in_free & (w_free >= (reg_pend_in + w_burst32));
    w_out_cond_full = i_en & w_out_ok & i_out_act & w_out_free & (w_avail >= (reg_pend_out + w_burst32));
    w_out_cond_tmo  = i_en & w_out_ok & i_out_act & w_out_free & (i_tmo != 16'd0) & (reg_tmo_cnt >= i_tmo)
                      & (w_avail > reg_pend_out);
    w_out_cond = w_out_cond_full | w_out_cond_tmo;
    w_out_keep = w_out_cond_full | (reg_mode_tmo & i_en & w_out_ok & i_out_act & (w_avail > reg_pend_out));
    w_left_avail = (w_avail > reg_pend_out) ? (w_avail - reg_pend_out) : 32'd0;
    w_tmo_words  = (w_left_avail > w_burst32) ? w_burst32 : w_left_avail;
    w_in_ack_ev  = (reg_fsm_in_current_state == ENUM_ST_REQ) & i_in_ack;
    w_out_ack_ev = (reg_fsm_out_current_state == ENUM_ST_REQ) & i_out_ack;
    w_in_clr     = i_clr | (i_cclr & w_in_same);
    w_out_clr    = i_clr | (i_cclr & w_out_same);
    w_in_raise   = (reg_fsm_in_current_state == ENUM_ST_IDLE) & w_in_cond & ~i_in_ack & ~i_clr & ~i_cclr;
    w_out_raise  = (reg_fsm_out_current_state == ENUM_ST_IDLE) & w_out_cond & ~i_out_ack & ~i_clr & ~i_cclr;
  end

  // Input channel FSM: IDLE to REQ when the condition holds, REQ to LOW on the acknowledge, LOW
  // to IDLE when the acknowledge falls. A request without an acknowledge returns to IDLE when its
  // condition no longer holds (final, disable, other context) or when the channel is cleared.
  always_comb begin : p_com_fsm_in
    w_fsm_in_nxt_state = reg_fsm_in_current_state;
    case (reg_fsm_in_current_state)
      ENUM_ST_IDLE: begin
        if (w_in_raise)
          w_fsm_in_nxt_state = ENUM_ST_REQ;
      end
      ENUM_ST_REQ: begin
        if (i_in_ack)
          w_fsm_in_nxt_state = ENUM_ST_LOW;
        else if (!w_in_cond || !w_in_same)
          w_fsm_in_nxt_state = ENUM_ST_IDLE;
      end
      ENUM_ST_LOW: begin
        if (!i_in_ack)
          w_fsm_in_nxt_state = ENUM_ST_IDLE;
      end
      default: w_fsm_in_nxt_state = ENUM_ST_IDLE;
    endcase
    if (w_in_clr)
      w_fsm_in_nxt_state = ENUM_ST_IDLE;
    o_in_req = (reg_fsm_in_current_state == ENUM_ST_REQ);
  end

  // Output channel FSM: same sequence with the output condition.
  always_comb begin : p_com_fsm_out
    w_fsm_out_nxt_state = reg_fsm_out_current_state;
    case (reg_fsm_out_current_state)
      ENUM_ST_IDLE: begin
        if (w_out_raise)
          w_fsm_out_nxt_state = ENUM_ST_REQ;
      end
      ENUM_ST_REQ: begin
        if (i_out_ack)
          w_fsm_out_nxt_state = ENUM_ST_LOW;
        else if (!w_out_keep || !w_out_same)
          w_fsm_out_nxt_state = ENUM_ST_IDLE;
      end
      ENUM_ST_LOW: begin
        if (!i_out_ack)
          w_fsm_out_nxt_state = ENUM_ST_IDLE;
      end
      default: w_fsm_out_nxt_state = ENUM_ST_IDLE;
    endcase
    if (w_out_clr)
      w_fsm_out_nxt_state = ENUM_ST_IDLE;
    o_out_req = (reg_fsm_out_current_state == ENUM_ST_REQ);
  end

  // Promised words and beats. The input promise grows by a burst at the acknowledge and falls
  // with each word pushed to the context of the burst; it ends with the message, so a short last
  // burst leaves no promise behind when that context stops absorbing. The output promise grows by
  // the words that will be popped (a burst, or the valid words of a timeout burst) and falls with
  // each popped word. reg_left counts the beats of all open bursts that the DMA has still to
  // read, so the padding flag follows the real bursts. A burst belongs to the context of its
  // request: a later change of the selection does not move the promise or the padding to another
  // context. If the selection changes in the cycle of the acknowledge, the valid words are those
  // counted with the request.
  always_comb begin : p_com_pend
    w_prom_in      = reg_pend_in + (w_in_ack_ev ? w_burst32 : 32'd0);
    w_pend_out_nxt = reg_pend_out;
    w_left_nxt     = reg_left;
    w_out_own      = (i_out_pop_ctx == reg_own_ctx);
    w_ack_words    = w_burst32;
    if (reg_mode_tmo)
      w_ack_words = w_out_same ? w_tmo_words : {23'b0, reg_dvld};
    w_in_own_push  = i_in_push_en & (i_in_push_ctx == reg_in_ctx);
    w_in_own_abs   = 1'b0;
    for (int idx = 0; idx < PARA_CTX_N; idx++) begin
      if (reg_in_ctx == LPARA_CTX_W'(idx))
        w_in_own_abs = i_ctx_abs[idx];
    end
    w_pend_in_nxt  = 32'd0;
    if (w_in_own_abs && w_in_own_push && (w_prom_in != 32'd0))
      w_pend_in_nxt = w_prom_in - 32'd1;
    else if (w_in_own_abs)
      w_pend_in_nxt = w_prom_in;
    if (w_out_ack_ev) begin
      w_pend_out_nxt = w_pend_out_nxt + w_ack_words;
      w_left_nxt     = w_left_nxt + w_burst32;
    end
    if (i_out_pop_en && w_out_own && (w_pend_out_nxt != 32'd0))
      w_pend_out_nxt = w_pend_out_nxt - 32'd1;
    if (i_out_beat && w_out_own && (reg_left != 32'd0))
      w_left_nxt = w_left_nxt - 32'd1;
    w_tmo_cnt_nxt = reg_tmo_cnt + 16'd1;
    if ((i_out_lvl != reg_lvl_prev) || (w_avail <= reg_pend_out) || w_out_cond_full || !i_en)
      w_tmo_cnt_nxt = 16'd0;
  end

  // Input channel state register: control state, reset to idle.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_fsm_in
    if (!i_rst_n_core)
      reg_fsm_in_current_state <= ENUM_ST_IDLE;
    else
      reg_fsm_in_current_state <= w_fsm_in_nxt_state;
  end

  // Output channel state register: control state, reset to idle.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_fsm_out
    if (!i_rst_n_core)
      reg_fsm_out_current_state <= ENUM_ST_IDLE;
    else
      reg_fsm_out_current_state <= w_fsm_out_nxt_state;
  end

  // Counters, timeout bookkeeping and the valid-word register, which is loaded with the request
  // and again with the acknowledge because words can arrive in between. A soft reset empties
  // the promises and the padding state; abort and clear do so for their own context. The context of
  // a burst is stored when its request is raised.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_cnt
    if (!i_rst_n_core) begin
      reg_pend_in  <= 32'd0;
      reg_pend_out <= 32'd0;
      reg_left     <= 32'd0;
      reg_tmo_cnt  <= 16'd0;
      reg_lvl_prev <= 16'd0;
      reg_pad      <= 1'b0;
      reg_bad_prev <= 1'b0;
      reg_dvld     <= 9'd0;
      reg_mode_tmo <= 1'b0;
      reg_own_ctx  <= '0;
      reg_in_ctx   <= '0;
    end else begin
      if (w_out_raise)
        reg_own_ctx <= i_ctx;
      if (w_in_raise)
        reg_in_ctx <= i_ctx;
      reg_lvl_prev <= i_out_lvl;
      reg_bad_prev <= w_bad;
      reg_pend_in  <= w_in_clr ? 32'd0 : w_pend_in_nxt;
      if (w_out_clr) begin
        reg_pend_out <= 32'd0;
        reg_left     <= 32'd0;
        reg_tmo_cnt  <= 16'd0;
        reg_pad      <= 1'b0;
        reg_dvld     <= 9'd0;
      end else begin
        reg_pend_out <= w_pend_out_nxt;
        reg_left     <= w_left_nxt;
        reg_tmo_cnt  <= w_tmo_cnt_nxt;
        reg_pad      <= (w_out_ack_ev & reg_mode_tmo) | (reg_pad & (w_left_nxt != 32'd0));
        if (w_out_ack_ev && reg_mode_tmo)
          reg_dvld <= 9'(w_ack_words);
        if (w_out_raise) begin
          reg_mode_tmo <= ~w_out_cond_full;
          if (!w_out_cond_full)
            reg_dvld <= 9'(w_tmo_words);
        end
      end
    end
  end

  // Status, padding flags and events: the padding is open from the acknowledge of a short burst
  // to its last beat; when its valid words are read, the rest of its beats is zero (o_pad_end).
  // The short burst is always the last open one, so the words of earlier bursts are read before
  // it; the timeout event is one pulse when a timeout burst is requested; the configuration event
  // is one pulse when an illegal burst size becomes active.
  always_comb begin : p_com_out
    o_act    = (reg_fsm_in_current_state != ENUM_ST_IDLE) | (reg_fsm_out_current_state != ENUM_ST_IDLE);
    o_dvld   = reg_dvld;
    o_pad_ok = reg_pad & (reg_left != 32'd0);
    o_pad_end = o_pad_ok & (reg_pend_out == 32'd0);
    o_pad_ctx = reg_own_ctx;
    o_ev_tmo = w_out_raise & ~w_out_cond_full;
    o_ev_cfg = w_bad & ~reg_bad_prev;
  end

endmodule
