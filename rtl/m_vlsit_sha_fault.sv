/*
 * Project      : VLSIT Common RTL library
 * Author       : Nguyen Quan and Claude Sonnet 5.5 (user)
 * AI Flow      : VLSIT RTL Generator AI Automation Flow
 * AI Flow Page : https://github.com/nguyenquanicd/VLSIT_RTL_Generator_AI_Model
 * Date         : 2026-11-10
 * Description  : Fault detection and response of the SHA2 and SHA3 hash IP (stage 2a, REQ-SEC-002).
 *                Duplicate-core detection compares the result of each built core with the result of
 *                its duplicate when the core reports done; recompute detection compares the result
 *                of the second run of a block with the stored result of the first run; parity
 *                detection takes the parity error flags of the cores, the context memory and the
 *                FIFOs. The compare result of the done cycle (o_mismatch) is combinational so that
 *                the sequencer does not store the result of a faulty block. The mismatch is
 *                registered; the registered fault event raises the fault interrupt and, one cycle
 *                later, the responses of sha_sec.resp are active: bit 0 gate the digest words,
 *                bit 1 lock the IP, bit 2 clear all contexts, bit 3 alarm. Gate and lock stay until
 *                the soft reset command.
 *                The outputs of the sequencer are compared with its duplicate in every cycle.
 *                With PARA_DUP2 = 1 the outputs of the digest selection and of the AXI subordinate
 *                are compared with those of their duplicates in the same way.
 *                Decisions: DEC-033 to DEC-035, DEC-044 to DEC-048, DEC-051 to DEC-053.
 */
`timescale 1ns/1ps

module m_vlsit_sha_fault #(
  // Parameter Description: SHA-224 and SHA-256 core is built.
  // Parameter values: 0 or 1; default is 1.
  // Parameter unit: flag
  parameter logic [31:0] PARA_EN_256 = 1,
  // Parameter Description: SHA-384, SHA-512 and SHA-512/t core is built.
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_EN_512 = 0,
  // Parameter Description: Keccak core is built.
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_EN_KEC = 0,
  // Parameter Description: width of the result of the sequencer (largest core state).
  // Parameter values: 256, 512 or 1600; default is 256.
  // Parameter unit: bits
  parameter logic [31:0] PARA_STW = 256,
  // Parameter Description: width of the Keccak result: 1600, or 3200 with the masked core.
  // Parameter values: 1600 or 3200; default is 1600.
  // Parameter unit: bits
  parameter logic [31:0] PARA_KECW = 1600,
  // Parameter Description: duplicate-core detection is built (the duplicates are in the top).
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_DUP = 0,
  // Parameter Description: parity detection is built.
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_PAR = 0,
  // Parameter Description: recompute detection is built.
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_REDO = 0,
  // Parameter Description: the alarm output is built.
  // Parameter values: 0 or 1; default is 0.
  // Parameter unit: flag
  parameter logic [31:0] PARA_ALARM = 0,
  // Parameter Description: detection and the gate, lock and alarm responses are always on.
  // Parameter values: 0 (selected by sha_sec) or 1; default is 1.
  // Parameter unit: flag
  parameter logic [31:0] PARA_ON = 1,
  // Parameter Description: width of the output vector of the sequencer and its duplicate.
  // Parameter values: 1 to 16384; default is 1.
  // Parameter unit: bits
  parameter logic [31:0] PARA_SQW = 1,
  // Parameter Description: the digest selection and the AXI subordinate have a duplicate.
  // Parameter values: 0 or 1; default is 0; 1 needs PARA_DUP = 1.
  // Parameter unit: flag
  parameter logic [31:0] PARA_DUP2 = 0,
  // Parameter Description: width of the compared outputs of the digest selection.
  // Parameter values: 1 to 1024; default is 1.
  // Parameter unit: bits
  parameter logic [31:0] PARA_OPW = 1,
  // Parameter Description: width of the compared outputs of the AXI subordinate.
  // Parameter values: 1 to 1024; default is 1.
  // Parameter unit: bits
  parameter logic [31:0] PARA_AXW = 1,
  localparam logic [31:0] LPARA_ANY = PARA_DUP | PARA_PAR | PARA_REDO
) (
  // Clock and reset
  input  wire                  i_clk_core,
  input  wire                  i_rst_n_core,
  input  wire                  i_srst,

  // Fields of the register sha_sec
  input  wire                  i_sec_fault,
  input  wire                  i_sec_fdup,
  input  wire                  i_sec_fpar,
  input  wire                  i_sec_fredo,
  input  wire  [3:0]           i_sec_resp,

  // Cores and their duplicates (the duplicate inputs are 0 when no duplicate is built)
  input  wire                  i_c256_done,
  input  wire  [255:0]         i_c256_res,
  input  wire                  i_c256_done_b,
  input  wire  [255:0]         i_c256_res_b,
  input  wire                  i_c512_done,
  input  wire  [511:0]         i_c512_res,
  input  wire                  i_c512_done_b,
  input  wire  [511:0]         i_c512_res_b,
  input  wire                  i_kec_done,
  input  wire  [PARA_KECW-1:0] i_kec_res,
  input  wire                  i_kec_done_b,
  input  wire  [PARA_KECW-1:0] i_kec_res_b,

  // Recompute: the result of the block that ends in this cycle and the pass it belongs to
  input  wire                  i_be_done,
  input  wire  [PARA_STW-1:0]  i_be_res,
  input  wire                  i_pass_first,
  input  wire                  i_pass_second,
  input  wire                  i_first_clr,

  // Outputs of the sequencer and of its duplicate, qualified (0 when no duplicate is built)
  input  wire  [PARA_SQW-1:0]  i_seq_a,
  input  wire  [PARA_SQW-1:0]  i_seq_b,

  // Outputs of the digest selection and of the AXI subordinate and of their duplicates, qualified
  // (0 when they have no duplicate)
  input  wire  [PARA_OPW-1:0]  i_outp_a,
  input  wire  [PARA_OPW-1:0]  i_outp_b,
  input  wire  [PARA_AXW-1:0]  i_axi_a,
  input  wire  [PARA_AXW-1:0]  i_axi_b,

  // Parity error flags (level or pulse) of the cores, the sequencer, the context memory and the
  // FIFOs; i_par_out is the flag of the output FIFO alone
  input  wire                  i_par_err,
  input  wire                  i_par_out,

  // Self-test: bit 0 core compare, bit 1 sequencer compare, bit 2 recompute compare, bit 3 digest
  // selection compare, bit 4 AXI compare. A selected compare sees one inverted bit.
  input  wire  [4:0]           i_tst,

  // Outputs of the second fault logic in the order pop_bad, alarm_set, wipe, gate, lock, ev_flt,
  // mismatch (0 when there is none)
  input  wire  [6:0]           i_peer,

  // Result of the compare in the done cycle, events and responses
  output logic                 o_mismatch,
  output logic                 o_ev_flt,
  output logic                 o_lock,
  output logic                 o_gate,
  output logic                 o_wipe,
  output logic                 o_alarm_set,
  output logic                 o_redo_en,
  output logic                 o_pop_bad
);

  logic                 w_en;
  logic                 w_en_dup;
  logic                 w_en_par;
  logic                 w_en_redo;
  logic [3:0]           w_resp;
  logic                 reg_mm_seq;
  logic                 w_mm_reg;
  logic                 w_mm_dup;
  logic                 w_mm_redo;
  logic                 w_par_hit;
  logic                 w_fault_now;
  logic                 reg_flt;
  logic                 reg_lock;
  logic                 reg_gate;
  logic [PARA_STW-1:0]  reg_first;
  logic [3199:0]        w_be_ext;
  logic [3199:0]        w_first_ext;

  // Enables and responses. With PARA_ON = 1 the detections that are built and the gate, lock and
  // alarm responses do not depend on the register sha_sec, so neither missing software nor an upset
  // of an enable bit switches them off (DEC-046). Recompute halves the throughput and is always
  // selected by software.
  always_comb begin : p_com_en
    w_en      = i_sec_fault | (PARA_ON != 32'd0);
    w_en_dup  = (PARA_DUP != 32'd0) & w_en & (i_sec_fdup | (PARA_ON != 32'd0));
    w_en_par  = (PARA_PAR != 32'd0) & w_en & (i_sec_fpar | (PARA_ON != 32'd0));
    w_en_redo = (PARA_REDO != 32'd0) & w_en & i_sec_fredo;
    w_resp    = i_sec_resp | ((PARA_ON != 32'd0) ? 4'b1011 : 4'b0000);
  end

  // Duplicate compare: the core and its duplicate shall report done in the same cycle with the same
  // result; a different done cycle or a different result is a mismatch.
  always_comb begin : p_com_dup
    w_mm_dup = 1'b0;
    if (PARA_DUP != 32'd0) begin
      if (PARA_EN_256 != 32'd0)
        w_mm_dup = w_mm_dup | (i_c256_done != i_c256_done_b)
                 | (i_c256_done & (i_c256_res != (i_c256_res_b ^ 256'(i_tst[0]))));
      if (PARA_EN_512 != 32'd0)
        w_mm_dup = w_mm_dup | (i_c512_done != i_c512_done_b)
                 | (i_c512_done & (i_c512_res != (i_c512_res_b ^ 512'(i_tst[0]))));
      if (PARA_EN_KEC != 32'd0)
        w_mm_dup = w_mm_dup | (i_kec_done != i_kec_done_b)
                 | (i_kec_done & (i_kec_res != (i_kec_res_b ^ PARA_KECW'(i_tst[0]))));
      w_mm_dup = w_mm_dup & w_en_dup;
    end
  end

  // Sequencer compare: every output of the sequencer equals that of its duplicate in every cycle.
  // The wide compare is registered to keep it out of the timing paths of the sequencer. The gate
  // closes from this register, one cycle after the wrong output.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_seq
    if (!i_rst_n_core)
      reg_mm_seq <= 1'b0;
    else
      reg_mm_seq <= w_en_dup & ~i_srst & (i_seq_a != (i_seq_b ^ PARA_SQW'(i_tst[1])));
  end

  // Compares of the digest selection and of the AXI subordinate, registered like that of the
  // sequencer. A digest word can leave the output FIFO two cycles after its push at the earliest,
  // so the gate is closed before a word of a faulty digest selection is read (DEC-051).
  if (PARA_DUP2 != 32'd0) begin : gen_dup2
    logic reg_mm_outp;
    logic reg_mm_axi;

    // Compare registers: control state, reset to no error.
    always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_dup2
      if (!i_rst_n_core) begin
        reg_mm_outp <= 1'b0;
        reg_mm_axi  <= 1'b0;
      end else begin
        reg_mm_outp <= w_en_dup & ~i_srst & (i_outp_a != (i_outp_b ^ PARA_OPW'(i_tst[3])));
        reg_mm_axi  <= w_en_dup & ~i_srst & (i_axi_a != (i_axi_b ^ PARA_AXW'(i_tst[4])));
      end
    end

    // Any registered compare that found a difference.
    assign w_mm_reg = reg_mm_seq | reg_mm_outp | reg_mm_axi;
  end else begin : gen_no_dup2
    logic w_unused_dup2;

    // Absent option: only the sequencer has a registered compare.
    assign w_mm_reg      = reg_mm_seq;
    assign w_unused_dup2 = (^i_outp_a) ^ (^i_outp_b) ^ (^i_axi_a) ^ (^i_axi_b) ^ (^i_tst[4:3]);
  end

  // Recompute compare: the second run of a block gives the same result as the first run.
  always_comb begin : p_com_redo
    w_mm_redo = 1'b0;
    w_be_ext    = '0;
    w_first_ext = '0;
    if (PARA_REDO != 32'd0) begin
      // The two runs use different random bits, so the shares of a masked result differ; the xor of
      // the two shares (the plain value; no register holds it) is compared (DEC-036).
      w_be_ext    = 3200'(i_be_res);
      w_first_ext = 3200'(reg_first) ^ 3200'(i_tst[2]);
      w_mm_redo = w_en_redo & i_be_done & i_pass_second
               & ((w_be_ext[1599:0] ^ w_be_ext[3199:1600]) != (w_first_ext[1599:0] ^ w_first_ext[3199:1600]));
    end
  end

  // Parity flags and the fault of this cycle.
  always_comb begin : p_com_flt
    w_par_hit   = w_en_par & i_par_err;
    w_fault_now = w_mm_dup | w_mm_redo | w_par_hit | w_mm_reg;
    o_mismatch  = w_mm_dup | w_mm_redo | i_peer[0];
  end

  // Registered fault, the lock and gate flags (they stay until the soft reset command) and the
  // stored result of the first run of a block.
  always_ff @(posedge i_clk_core, negedge i_rst_n_core) begin : p_ff_flt
    if (!i_rst_n_core) begin
      reg_flt  <= 1'b0;
      reg_lock <= 1'b0;
      reg_gate <= 1'b0;
    end else begin
      reg_flt  <= w_fault_now & ~i_srst;
      if (i_srst) begin
        reg_lock <= 1'b0;
        reg_gate <= 1'b0;
      end else if (reg_flt) begin
        reg_lock <= reg_lock | w_resp[1];
        reg_gate <= reg_gate | w_resp[0];
      end
    end
  end

  // The stored result is zeroed with the cores: after the compare, on abort, clear and soft reset.
  always_ff @(posedge i_clk_core) begin : p_ff_first
    if (i_be_done && i_pass_first)
      reg_first <= i_be_res;
    else if (i_first_clr)
      reg_first <= '0;
  end

  // Outputs: the event is the registered fault; the responses follow the register sha_sec.resp. The
  // gate is closed in the cycle of the event, or one cycle before it for a registered compare.
  // o_pop_bad blocks the digest word that leaves the output FIFO with a parity error in this cycle
  // (DEC-044). The outputs of the second fault logic are added, so each one alone gives them.
  always_comb begin : p_com_out
    o_ev_flt    = ((LPARA_ANY != 32'd0) & reg_flt) | i_peer[1];
    o_lock      = reg_lock | i_peer[2];
    o_gate      = reg_gate | ((reg_flt | w_mm_reg) & w_resp[0]) | i_peer[3];
    o_wipe      = (reg_flt & w_resp[2]) | i_peer[4];
    o_alarm_set = (reg_flt & w_resp[3] & (PARA_ALARM != 32'd0)) | i_peer[5];
    o_redo_en   = w_en_redo;
    o_pop_bad   = (w_en_par & i_par_out & w_resp[0]) | i_peer[6];
  end

endmodule
