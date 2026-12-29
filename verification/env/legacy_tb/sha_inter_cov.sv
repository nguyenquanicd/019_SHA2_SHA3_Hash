/*
 * Interaction coverage and progress checks of the blocks (rules R-330, R-331 and R-337), testbench only.
 * A bin is one operation that is taken while a block is in a state: block, operation, state, own or other context, variant.
 * The bin waits in "pend" of the context that owns the state and counts only when a later digest of that context compares
 * equal (task credit), so a hit whose consequence nobody checks is not counted. An abort, clear or soft reset drops what waits
 * for the context; a self-freed FIFO is judged by the next message.
 * The limits of the progress checks come from the specification: 10.4 (round robin bound, FIFO clear time), 11.3 (events).
 * Lines "IBIN block operation state relation variant seen checked" are read by gen_interaction_json.py.
 */
`define ICD tb_sha_top.dut
module sha_inter_cov #(
  parameter integer CTXN = 4,
  parameter integer IND  = 64,
  parameter integer OUTD = 32,
  parameter integer DW   = 64,
  parameter integer MASK = 0,
  parameter integer ASYNC = 0,
  parameter real    RATIO = 1.0   // period of the core clock over that of the APB clock
) (
  input wire clk,
  input wire rst_n,
  input wire off            // a fault was injected or found: the progress checks do not apply any more
);
  localparam integer NO = 12, NS = 6, NB = 7 * NO * NS * 9;
  localparam integer SEQ = 0, AXI = 1, FIN = 2, FOUT = 3, OUTP = 4, PRNG = 5, CSR = 6;
  localparam integer INIT = 0, FINAL = 1, ABORT = 2, CLEAR = 3, SRST = 4, SEED = 5, PUSH = 6, POP = 7, PUSHPOP = 8, DIG = 9, BREQ = 10, W1C = 11;
  localparam integer OWN = 0, OTHER = 1, ALL = 2;

  string sb [7]  = '{"seq", "axi_sub", "in_fifo", "out_fifo", "outp", "prng", "csr"};
  string so [NO] = '{"init", "final", "abort", "clear", "soft_reset", "seed", "push", "pop", "push_pop", "digest", "block_request", "irq_clear"};
  string sr [3]  = '{"own", "other", "all"};
  string ss [7][NS] = '{'{"assemble", "queued", "run", "sweep", "-", "-"}, '{"write_open", "read_open", "-", "-", "-", "-"},
                        '{"empty", "partial", "full", "clearing", "-", "-"}, '{"empty", "partial", "full", "clearing", "-", "-"},
                        '{"pushing", "blocked", "clearing", "-", "-", "-"}, '{"unseeded", "warming", "ready", "masking", "-", "-"},
                        '{"command_alone", "command_with_others", "event_set", "no_event", "-", "-"}};
  string sv [7][3] = '{'{"sha256", "sha512", "keccak"}, '{"moving", "stalled", "-"}, '{"any", "-", "-"}, '{"any", "-", "-"},
                       '{"hash", "shake", "-"}, '{"any", "-", "-"}, '{"any", "one", "cdone"}};

  integer seen [0:NB-1];
  integer good [0:NB-1];
  bit [NB-1:0] pend  [0:16];      // 0 to 15: context that owns the state, 16: any masked context
  bit [NB-1:0] later [0:15];      // moves to pend at the next init of the context
  bit          mk    [0:15];
  initial begin
    for (int b = 0; b < NB; b++) begin seen[b] = 0; good[b] = 0; end
    for (int c = 0; c < 17; c++) pend[c] = '0;
    for (int c = 0; c < 16; c++) begin later[c] = '0; mk[c] = 0; end
  end

  function automatic integer bin(input integer b, input integer o, input integer s, input integer r, input integer v);
    return (((b * NO + o) * NS + s) * 3 + r) * 3 + v;
  endfunction
  task automatic hit(input integer b, input integer o, input integer s, input integer r, input integer v, input integer owner);
    integer k;
    k = bin(b, o, s, r, v); seen[k] = seen[k] + 1; pend[owner][k] = 1'b1;
  endtask
  task automatic take(input integer c);
    if (pend[c] != '0) begin
      for (int k = 0; k < NB; k++) if (pend[c][k]) good[k] = good[k] + 1;
      pend[c] = '0;
    end
  endtask
  // a digest of context c compared equal
  task automatic credit(input integer c);
    take(c);
    if (mk[c]) take(16);
  endtask

  // ---- progress checks -------------------------------------------------------------------------------------------------
  localparam integer NP = 14;
  integer ph [0:NP-1];
  integer pf [0:NP-1];
  string  pn [0:NP-1];
  initial begin
    for (int k = 0; k < NP; k++) begin ph[k] = 0; pf[k] = 0; end
    pn[0] = "SEQ-01 a context with a block to hash is served after at most PARA_CTX_N + 1 blocks of other contexts (10.4)";
    pn[1] = "SEQ-02 a context with a block to hash gets its first word read within the time of these blocks (10.4)";
    pn[2] = "SEQ-03 a context after final whose words are all read has its digest within three such times (10.1, 10.4)";
    pn[3] = "FIFO-01 a pushed word can be read within 2 cycles (10.4)";
    pn[4] = "FIFO-02 a cleared FIFO takes the next word within N + 18 cycles (10.4, DEC-021)";
    pn[5] = "OUT-01 a waiting digest word is pushed within PARA_CTX_N + 2 cycles while its FIFO has room (10.1, 10.4)";
    pn[6] = "CSR-01 an event that meets a write 1 to clear stays set (11.3)";
    pn[7] = "CSR-02 a command bit is cleared by the hardware within 8 cycles, a seed command after the masked block (10.2, DEC-056)";
    pn[8] = "PRNG-01 the source is seeded within 40 cycles after the seed was loaded (OP-009)";
    pn[10] = "PRNG-02 a new seed ends the seeded state in the next cycle, until its warm-up is done (OP-009)";
    pn[11] = "FLT-01 the result of a block with a compare mismatch is not written to the state memory (DEC-033)";
    pn[12] = "APB-01 PREADY comes within the wait states of 11.4 (0 on an error, 1 on one clock, ceil(8 x Tcore / Tapb) + 7 on two clocks)";
    pn[13] = "FLT-02 a block whose cores reported done in different cycles is not written, whichever core was first (DEC-061)";
    pn[9] = "CSR-03 a write 1 to clear without an event clears the bit (6.4)";
  end
  task automatic chk(input integer id, input bit ok);
    ph[id] = ph[id] + 1;
    if (!ok) begin
      pf[id] = pf[id] + 1;
      if (pf[id] <= 5) $display("ASSERT FAIL @%0t: %0s [test %0s]", $time, pn[id], tb_sha_top.cur_tag);
    end
  endtask

  function automatic integer blkw(input logic [3:0] a);           // words of a block (FIPS 180-4, FIPS 202)
    case (a)
      4'd2, 4'd3, 4'd4, 4'd5: return 128 * 8 / DW;
      4'd8:  return 144 * 8 / DW;
      4'd9, 4'd13: return 136 * 8 / DW;
      4'd10: return 104 * 8 / DW;
      4'd11: return 72 * 8 / DW;
      4'd12: return 168 * 8 / DW;
      default: return 64 * 8 / DW;
    endcase
  endfunction
  function automatic integer cls(input logic [3:0] a);
    return (a <= 4'd1) ? 0 : ((a <= 4'd5) ? 1 : 2);
  endfunction
  // time of one block: twice the longest core run (recompute), the longest assembly and the state changes
  localparam integer BT  = 2 * 82 + 168 * 8 / DW + 8;
  localparam integer LIM = (CTXN + 2) * BT;

  integer w_cyc [0:15];
  integer w_blk [0:15];
  integer w_fin [0:15];
  integer w_rd  [0:15];
  integer w_clr [0:31];            // 0 to 15 input FIFO, 16 to 31 output FIFO
  integer w_psh [0:15];
  integer w_cmd, w_sd;
  logic [7:0]  c_one;
  logic [15:0] c_cd, c_cd2, x_cd;
  logic [7:0]  x_one;
  initial begin
    for (int c = 0; c < 16; c++) begin w_cyc[c] = 0; w_blk[c] = 0; w_fin[c] = 0; w_rd[c] = 0; w_clr[c] = 0; w_clr[c+16] = 0; w_psh[c] = 0; end
    w_cmd = 0; w_sd = -1; c_one = 0; c_cd = 0; c_cd2 = 0; x_one = 0; x_cd = 0;
  end

  // ---- sampling: all signals are settled at the falling edge ----------------------------------------------------------------
  logic run_pr;
  generate
    if (MASK != 0) begin : g_pr
      assign run_pr = `ICD.gen_prng.u_prng.reg_run;
    end else begin : g_npr
      assign run_pr = 1'b0;
    end
  endgenerate

  integer cx, op, st;
  logic   breq, breq_d, oth_d;
  logic   stl_w, stl_r;            // the burst waited in the cycle before: a clear itself makes the FIFO full
  logic [5:0] cmdv;
  initial begin breq_d = 0; oth_d = 0; stl_w = 0; stl_r = 0; end

  task automatic seq_ev(input integer o, input integer c);         // c < 0: every context
    integer w;
    if (`ICD.u_seq.reg_fsm_fe_current_state != 2'd0) begin
      w = integer'(`ICD.u_seq.reg_fe_ctx);
      hit(SEQ, o, 0, (c < 0) ? ALL : ((c == w) ? OWN : OTHER), cls(`ICD.u_seq.reg_calg[w]), w);
    end
    if (`ICD.u_seq.reg_pf_valid && (`ICD.u_seq.reg_fsm_be_current_state == 2'd2)) begin
      w = integer'(`ICD.u_seq.reg_pf_ctx);
      hit(SEQ, o, 1, (c < 0) ? ALL : ((c == w) ? OWN : OTHER), cls(`ICD.u_seq.reg_pf_alg), w);
    end
    if (`ICD.u_seq.reg_fsm_be_current_state == 2'd2) begin
      w = integer'(`ICD.u_seq.reg_be_ctx);
      hit(SEQ, o, 2, (c < 0) ? ALL : ((c == w) ? OWN : OTHER), cls(`ICD.u_seq.reg_be_alg), w);
    end
  endtask
  task automatic axi_ev(input integer o, input integer c);
    integer w;
    if ((`ICD.u_axi_sub.reg_fsm_wr_current_state == 2'd1) && (o != PUSH)) begin
      w = integer'(`ICD.u_axi_sub.reg_w_ctx);
      hit(AXI, o, 0, (c < 0) ? ALL : ((c == w) ? OWN : OTHER), stl_w ? 1 : 0, w);
    end
    if ((`ICD.u_axi_sub.reg_fsm_rd_current_state == 1'b1) && (o != POP)) begin
      w = integer'(`ICD.u_axi_sub.reg_r_ctx);
      hit(AXI, o, 1, (c < 0) ? ALL : ((c == w) ? OWN : OTHER), stl_r ? 1 : 0, w);
    end
  endtask
  task automatic out_ev(input integer o, input integer c);
    integer w;
    // digest words wait: "pushing" while their FIFO has room, "blocked" when it is full
    for (int k = 0; k < CTXN; k++)
      if (`ICD.u_outp.i_push_flag[k] && !`ICD.u_outp.reg_fin[k] && !`ICD.u_out_fifo.w_blk[k])
        hit(OUTP, o, (integer'(`ICD.u_out_fifo.reg_lvl[k]) == OUTD) ? 1 : 0, (c < 0) ? ALL : ((c == k) ? OWN : OTHER),
            (`ICD.w_ctx_alg[k] >= 4'd12) ? 1 : 0, k);
    // a digest is ready while the FIFO of its context is still being cleared
    if ((o == DIG) && (c >= 0) && `ICD.u_out_fifo.w_blk[c]) hit(OUTP, o, 2, OWN, (`ICD.w_ctx_alg[c] >= 4'd12) ? 1 : 0, c);
  endtask
  task automatic cmd_ev(input integer o, input integer c);
    seq_ev(o, c); axi_ev(o, c); out_ev(o, c);
  endtask
  function automatic integer lvst(input bit blk, input bit full, input integer lvl);
    return blk ? 3 : (full ? 2 : ((lvl != 0) ? 1 : 0));
  endfunction

  always @(negedge clk) if (rst_n) begin
    cx = integer'(`ICD.w_ctrl_ctxsel);
    // what an ended message still waits for is dropped
    if (`ICD.u_seq.w_do_srst) begin for (int c = 0; c < 16; c++) begin pend[c] = '0; later[c] = '0; end pend[16] = '0; end
    if (`ICD.u_seq.w_do_abort || `ICD.u_seq.w_do_clear) begin pend[cx] = '0; later[cx] = '0; end
    if (`ICD.u_seq.w_do_init) begin
      pend[cx] = pend[cx] | later[cx]; later[cx] = '0;
      mk[cx] = (MASK != 0) && `ICD.w_ctrl_mask && (`ICD.w_ctrl_algo >= 4'd8);
      if (`ICD.u_seq.reg_swp_act) hit(SEQ, INIT, 3, OWN, cls(`ICD.w_ctrl_algo), cx);
    end

    // commands
    cmdv = {`ICD.w_cmd_seed, `ICD.w_cmd_final, `ICD.w_cmd_init, `ICD.w_cmd_clear, `ICD.w_cmd_abort, `ICD.w_cmd_srst};
    op = -1;
    if (`ICD.u_seq.w_sel_srst) op = SRST;
    else if (`ICD.u_seq.w_sel_abort) op = ABORT;
    else if (`ICD.u_seq.w_sel_clear) op = CLEAR;
    else if (`ICD.u_seq.w_sel_init)  op = INIT;
    else if (`ICD.u_seq.w_sel_final) op = FINAL;
    if ((op >= 0) && (cx < CTXN)) begin
      cmd_ev(op, (op == SRST) ? -1 : cx);
      hit(CSR, op, (($countones(cmdv) > 1) || oth_d) ? 1 : 0, ALL, 0, cx);
    end
    if (`ICD.u_seq.w_do_seed) seq_ev(SEED, 16);
    oth_d = ($countones(cmdv) > 1) || (oth_d && (cmdv != 0));

    // words
    if (`ICD.w_in_push_en) begin seq_ev(PUSH, integer'(`ICD.w_in_push_ctx)); axi_ev(PUSH, integer'(`ICD.w_in_push_ctx)); end
    if (`ICD.w_out_pop_en) begin
      seq_ev(POP, integer'(`ICD.w_out_pop_ctx)); axi_ev(POP, integer'(`ICD.w_out_pop_ctx)); out_ev(POP, integer'(`ICD.w_out_pop_ctx));
    end
    for (int c = 0; c < CTXN; c++)
      if (`ICD.u_seq.w_be_fin_v[c] || `ICD.u_seq.w_be_perm_v[c]) out_ev(DIG, c);

    // FIFOs
    for (int c = 0; c < CTXN; c++) begin
      op = `ICD.u_in_fifo.i_clr_ctx[c] ? CLEAR : ((`ICD.u_in_fifo.w_push_ok[c] && `ICD.u_in_fifo.w_pop_ok[c]) ? PUSHPOP
         : (`ICD.u_in_fifo.w_push_ok[c] ? PUSH : (`ICD.u_in_fifo.w_pop_ok[c] ? POP : -1)));
      if (op >= 0) begin
        st = bin(FIN, op, lvst(`ICD.u_in_fifo.w_blk[c], integer'(`ICD.u_in_fifo.reg_lvl[c]) == IND, integer'(`ICD.u_in_fifo.reg_lvl[c])), OWN, 0);
        seen[st] = seen[st] + 1;
        if (op == CLEAR) later[c][st] = 1'b1; else pend[c][st] = 1'b1;
        for (int k = 0; k < CTXN; k++)
          if ((k != c) && !`ICD.u_in_fifo.w_blk[k] && (`ICD.u_in_fifo.reg_lvl[k] != 0))
            hit(FIN, op, (integer'(`ICD.u_in_fifo.reg_lvl[k]) == IND) ? 2 : 1, OTHER, 0, k);
      end
      op = `ICD.u_out_fifo.i_clr_ctx[c] ? CLEAR : ((`ICD.u_out_fifo.w_push_ok[c] && `ICD.u_out_fifo.w_pop_ok[c]) ? PUSHPOP
         : (`ICD.u_out_fifo.w_push_ok[c] ? PUSH : (`ICD.u_out_fifo.w_pop_ok[c] ? POP : -1)));
      if (op >= 0) begin
        st = bin(FOUT, op, lvst(`ICD.u_out_fifo.w_blk[c], integer'(`ICD.u_out_fifo.reg_lvl[c]) == OUTD, integer'(`ICD.u_out_fifo.reg_lvl[c])), OWN, 0);
        seen[st] = seen[st] + 1;
        if (op == CLEAR) later[c][st] = 1'b1; else pend[c][st] = 1'b1;
        for (int k = 0; k < CTXN; k++)
          if ((k != c) && !`ICD.u_out_fifo.w_blk[k] && (`ICD.u_out_fifo.reg_lvl[k] != 0))
            hit(FOUT, op, (integer'(`ICD.u_out_fifo.reg_lvl[k]) == OUTD) ? 2 : 1, OTHER, 0, k);
      end
    end

    // random bit source
    if (MASK != 0) begin
      st = !`ICD.w_seeded ? (run_pr ? 1 : 0) : (((`ICD.u_seq.reg_fsm_be_current_state == 2'd2) && `ICD.u_seq.reg_be_mask) ? 3 : 2);
      if (`ICD.w_cmd_seed && `ICD.u_seq.w_seed_req) hit(PRNG, SEED, st, ALL, 0, 16);
      if (`ICD.u_seq.w_do_srst) hit(PRNG, SRST, st, ALL, 0, 16);
      breq = |((`ICD.u_seq.w_fe_el | `ICD.u_seq.w_fe_wait) & `ICD.u_seq.reg_cmask);
      if (breq && !breq_d) hit(PRNG, BREQ, st, ALL, 0, 16);
      breq_d = breq;
    end

    stl_w = `ICD.i_axi_wvalid && !`ICD.o_axi_wready;
    stl_r = `ICD.o_axi_rvalid && !`ICD.i_axi_rready;

    // ---- progress ----
    if (!off) begin
      for (int c = 0; c < CTXN; c++) begin
        // sequencer: round robin bound, counted in blocks and in cycles
        if (`ICD.w_ctrl_en && !`ICD.w_lock && (!`ICD.u_seq.reg_cmask[c] || `ICD.w_seeded) && !`ICD.w_cmd_seed && !`ICD.w_clr_ctx[c]
            && !(`ICD.w_in_pop_en && (integer'(`ICD.w_in_pop_ctx) == c))
            && (((`ICD.u_seq.reg_cst[c] == 4'd1) && (integer'(`ICD.u_in_fifo.reg_lvl[c]) > blkw(`ICD.u_seq.reg_calg[c])))
                || ((`ICD.u_seq.reg_cst[c] == 4'd2) && (`ICD.u_in_fifo.reg_lvl[c] != 0)))) begin
          w_cyc[c] = w_cyc[c] + 1;
          if (|{`ICD.u_seq.o_c256_start, `ICD.u_seq.o_c512_start, `ICD.u_seq.o_kec_start}
              && (integer'(`ICD.u_seq.reg_pf_ctx) != c) && !`ICD.u_seq.reg_be_pass) w_blk[c] = w_blk[c] + 1;
          if (w_cyc[c] == LIM) chk(1, 1'b0);
        end else begin
          if (w_cyc[c] != 0) begin chk(0, w_blk[c] <= CTXN + 1); if (w_cyc[c] < LIM) chk(1, 1'b1); end
          w_cyc[c] = 0; w_blk[c] = 0;
        end
        if ((`ICD.u_seq.reg_cst[c] == 4'd2) && (`ICD.u_in_fifo.reg_lvl[c] == 0) && `ICD.w_ctrl_en && !`ICD.w_lock && !`ICD.w_cmd_seed
            && (!`ICD.u_seq.reg_cmask[c] || `ICD.w_seeded) && !`ICD.w_clr_ctx[c]) begin
          w_fin[c] = w_fin[c] + 1;
          if (w_fin[c] == 3 * LIM) chk(2, 1'b0);
        end else begin
          if ((w_fin[c] != 0) && (w_fin[c] < 3 * LIM)) chk(2, 1'b1);
          w_fin[c] = 0;
        end
        // input FIFO: readable after a push, writable after a clear
        if ((`ICD.u_in_fifo.reg_lvl[c] != 0) && !`ICD.u_in_fifo.w_blk[c] && `ICD.u_in_fifo.o_empty[c]) begin
          w_rd[c] = w_rd[c] + 1;
          if (w_rd[c] == 3) chk(3, 1'b0);
        end else begin
          if ((w_rd[c] != 0) && (w_rd[c] < 3)) chk(3, 1'b1);
          w_rd[c] = 0;
        end
        for (int f = 0; f < 2; f++) begin
          if ((f == 0) ? `ICD.u_in_fifo.w_blk[c] : `ICD.u_out_fifo.w_blk[c]) begin
            w_clr[c+16*f] = w_clr[c+16*f] + 1;
            if (w_clr[c+16*f] == ((f == 0) ? IND : OUTD) + 19) chk(4, 1'b0);
          end else begin
            if ((w_clr[c+16*f] != 0) && (w_clr[c+16*f] < ((f == 0) ? IND : OUTD) + 19)) chk(4, 1'b1);
            w_clr[c+16*f] = 0;
          end
        end
        // digest selection
        if (`ICD.u_outp.i_push_flag[c] && !`ICD.u_outp.i_out_full[c] && !`ICD.w_clr_ctx[c]
            && !(`ICD.w_out_push_en && (integer'(`ICD.w_out_push_ctx) == c))) begin
          w_psh[c] = w_psh[c] + 1;
          if (w_psh[c] == CTXN + 3) chk(5, 1'b0);
        end else begin
          if ((w_psh[c] < CTXN + 3) && `ICD.w_out_push_en && (integer'(`ICD.w_out_push_ctx) == c)) chk(5, 1'b1);
          w_psh[c] = 0;
        end
      end
      // events that met a clear, one and two cycles later; the clear of the other bits
      if (c_one != 0) begin chk(6, (`ICD.w_raw_one & c_one) == c_one); end
      if (c_cd2 != 0) begin chk(6, (`ICD.w_raw_cdone & c_cd2) == c_cd2); end
      if ((x_one != 0) || (x_cd != 0)) chk(9, ((`ICD.w_raw_one & x_one) == 0) && ((`ICD.w_raw_cdone & x_cd) == 0));
      c_cd2 = c_cd;
      c_one = 0; c_cd = 0; x_one = 0; x_cd = 0;
      if (`ICD.u_irq.w_raw_wr) begin
        c_one = `ICD.u_csr.reg_wdata[23:16] & `ICD.u_csr.w_wmask[23:16] & `ICD.u_irq.w_set_one;
        c_cd  = `ICD.u_csr.reg_wdata[15:0] & `ICD.u_csr.w_wmask[15:0] & `ICD.u_irq.w_set_cdone;
        x_one = `ICD.u_csr.reg_wdata[23:16] & `ICD.u_csr.w_wmask[23:16] & ~`ICD.u_irq.w_set_one & `ICD.w_raw_one;
        x_cd  = `ICD.u_csr.reg_wdata[15:0] & `ICD.u_csr.w_wmask[15:0] & ~`ICD.u_irq.w_set_cdone & `ICD.w_raw_cdone;
        // these bins are observed by CSR-01 and CSR-03 themselves
        for (int v = 1; v < 3; v++) begin
          if ((v == 1) ? (c_one != 0) : (c_cd != 0)) begin st = bin(CSR, W1C, 2, ALL, v); seen[st]++; good[st]++; end
          if ((v == 1) ? (x_one != 0) : (x_cd != 0)) begin st = bin(CSR, W1C, 3, ALL, v); seen[st]++; good[st]++; end
        end
      end
      // command bits
      if (cmdv[4:0] != 0 || (`ICD.w_cmd_seed && !`ICD.u_seq.w_seed_hold)) begin
        w_cmd = w_cmd + 1;
        if (w_cmd == 9) chk(7, 1'b0);
      end else begin
        if ((w_cmd != 0) && (w_cmd < 9)) chk(7, 1'b1);
        w_cmd = 0;
      end
      if ((MASK != 0)) begin
        if ((w_sd == 0) && !`ICD.u_seq.w_do_srst) chk(10, !`ICD.w_seeded);
        if (`ICD.w_seeded || `ICD.u_seq.w_do_srst) begin if ((w_sd >= 0) && (w_sd < 40) && `ICD.w_seeded) chk(8, 1'b1); w_sd = -1; end
        if (`ICD.u_seq.w_do_seed) w_sd = 0;
        else if (w_sd >= 0) begin w_sd = w_sd + 1; if (w_sd == 40) chk(8, 1'b0); end
      end
    end
  end else begin
    for (int c = 0; c < 17; c++) pend[c] = '0;
    for (int c = 0; c < 16; c++) begin later[c] = '0; w_cyc[c] = 0; w_blk[c] = 0; w_fin[c] = 0; w_rd[c] = 0; w_clr[c] = 0; w_clr[c+16] = 0; w_psh[c] = 0; end
    w_cmd = 0; w_sd = -1; c_one = 0; c_cd = 0; c_cd2 = 0; x_one = 0; x_cd = 0; oth_d = 0;
  end

  // also while faults are injected
  always @(negedge clk) if (rst_n && `ICD.u_seq.w_be_done && `ICD.u_seq.i_mismatch) chk(11, !`ICD.u_seq.o_wra_en);

  // a different done cycle anywhere in the run of a block, seen from the cores and not from the sequencer
  bit skew = 0;
  always @(negedge clk) if (!rst_n) skew = 0; else begin
    if (`ICD.u_seq.w_be_done && skew) chk(13, !`ICD.u_seq.o_wra_en);
    if (|{`ICD.u_seq.o_c256_start, `ICD.u_seq.o_c512_start, `ICD.u_seq.o_kec_start}) skew = 0;
    else if ((`ICD.u_seq.reg_fsm_be_current_state == 2'd2) && !`ICD.u_seq.w_be_done && `ICD.u_seq.i_mismatch) skew = 1;
  end

  // wait states of every APB transfer; a transfer that meets a reset is not judged
  integer aw = 0;
  bit     av = 0;
  localparam integer AWMAX = (ASYNC != 0) ? integer'($ceil(8.0 * RATIO)) + 7 : 1;
  always @(negedge rst_n) av = 0;
  always @(posedge `ICD.i_clk_apb) begin
    if (!rst_n || !`ICD.i_apb_psel) av = 0;
    else if (!`ICD.i_apb_penable) begin av = 1; aw = 0; end
    else if (av && `ICD.o_apb_pready) begin chk(12, aw <= (`ICD.o_apb_pslverr ? 0 : AWMAX)); av = 0; end
    else if (av) begin aw = aw + 1; if (aw == AWMAX + 1) begin chk(12, 1'b0); av = 0; end end
  end

  // state of context c, for the script command trig: 0 assemble, 1 queued while a block runs, 2 run, 3 digest words wait
  function automatic bit in_state(input integer s, input integer c);
    case (s)
      0: return (`ICD.u_seq.reg_fsm_fe_current_state != 2'd0) && (integer'(`ICD.u_seq.reg_fe_ctx) == c);
      1: return `ICD.u_seq.reg_pf_valid && (integer'(`ICD.u_seq.reg_pf_ctx) == c) && (`ICD.u_seq.reg_fsm_be_current_state == 2'd2);
      2: return (`ICD.u_seq.reg_fsm_be_current_state == 2'd2) && (integer'(`ICD.u_seq.reg_be_ctx) == c);
      default: return `ICD.u_outp.i_push_flag[c] && !`ICD.u_outp.reg_fin[c];
    endcase
  endfunction

  // the table of the suite; returns the number of failed progress checks
  function automatic integer report();
    integer k;
    report = 0;
    for (int b = 0; b < 7; b++) for (int o = 0; o < NO; o++) for (int s = 0; s < NS; s++) for (int r = 0; r < 3; r++) for (int v = 0; v < 3; v++) begin
      k = bin(b, o, s, r, v);
      if (seen[k] != 0) $display("IBIN %0s %0s %0s %0s %0s %0d %0d", sb[b], so[o], ss[b][s], sr[r], sv[b][v], seen[k], good[k]);
    end
    for (int p = 0; p < NP; p++) begin
      $display("ASSERT %-3d hits=%-9d fails=%-4d %s", 200 + p, ph[p], pf[p], pn[p]);
      if (pf[p] != 0) report = report + 1;
    end
  endfunction
endmodule
`undef ICD
