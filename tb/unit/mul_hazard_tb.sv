// Unit testbench for hazard_unit.sv and mul_unit.sv (RV32M)
`timescale 1ns/1ps
module mul_hazard_tb;
  import rv32_pkg::*;

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  // hazard_unit signals
  logic       id_valid, id_uses_rs1, id_uses_rs2, id_uses_rd;
  logic [4:0] id_rs1, id_rs2, id_rd;
  logic       ex_valid, ex_rf_we, ex_mem_read, ex_redirect, ex_stall;
  logic [4:0] ex_rd;
  logic       mem_valid, mem_rf_we;
  logic [4:0] mem_rd;
  fwd_sel_e   id_fwd_a, id_fwd_b, id_fwd_c;
  logic       pc_en, if_id_en, id_ex_en, ex_mem_en;
  logic       flush_if_id, flush_id_ex, flush_ex_mem;

  hazard_unit u_haz (
    .id_valid(id_valid), .id_rs1_addr(id_rs1), .id_rs2_addr(id_rs2), .id_rd_addr(id_rd),
    .id_uses_rs1(id_uses_rs1), .id_uses_rs2(id_uses_rs2), .id_uses_rd(id_uses_rd),
    .ex_valid(ex_valid), .ex_rf_we(ex_rf_we),
    .ex_rd_addr(ex_rd), .ex_mem_read(ex_mem_read),
    .ex_redirect(ex_redirect), .ex_stall(ex_stall),
    .mem_valid(mem_valid), .mem_rf_we(mem_rf_we), .mem_rd_addr(mem_rd),
    .id_fwd_a(id_fwd_a), .id_fwd_b(id_fwd_b), .id_fwd_c(id_fwd_c),
    .pc_en(pc_en), .if_id_en(if_id_en), .id_ex_en(id_ex_en), .ex_mem_en(ex_mem_en),
    .flush_if_id(flush_if_id), .flush_id_ex(flush_id_ex), .flush_ex_mem(flush_ex_mem)
  );

  // mul_unit signals
  logic        m_rst, m_start, m_stall, m_done;
  muldiv_op_e  m_op;
  logic [31:0] m_a, m_b, m_res;

  mul_unit u_mul (
    .clk(clk), .rst(m_rst), .start(m_start),
    .op(m_op), .op_a(m_a), .op_b(m_b),
    .stall(m_stall), .done(m_done), .result(m_res)
  );

  task automatic run_muldiv(
    input muldiv_op_e op,
    input logic [31:0] a,
    input logic [31:0] b,
    input logic [31:0] expected,
    input string name
  );
    int cyc = 0;
    @(negedge clk);
    m_op    = op;
    m_a     = a;
    m_b     = b;
    m_start = 1'b1;
    #1;
    assert (m_stall === 1'b1) else $fatal(1, "%s: expected stall=1 on start", name);
    @(posedge clk);
    @(negedge clk);
    m_start = 1'b0;
    while (!m_done && cyc < 45) begin
      assert (m_stall === 1'b1) else $fatal(1, "%s: expected stall=1 while busy (cyc=%0d)", name, cyc);
      @(posedge clk);
      #1;
      cyc++;
    end
    assert (m_done === 1'b1 && m_stall === 1'b0) else $fatal(1, "%s: timeout/stall mismatch", name);
    assert (m_res === expected) else
      $fatal(1, "%s mismatch: got 0x%08h, expected 0x%08h", name, m_res, expected);
    @(posedge clk); // transition back to ST_IDLE
  endtask

  initial begin
    // --- 1. Test hazard_unit ---
    id_valid = 1'b1; id_uses_rs1 = 1'b1; id_uses_rs2 = 1'b1; id_uses_rd = 1'b1;
    id_rs1 = 5'd3; id_rs2 = 5'd4; id_rd = 5'd5;
    ex_valid = 1'b1; ex_rf_we = 1'b1; ex_rd = 5'd3;
    ex_mem_read = 1'b0; ex_redirect = 1'b0; ex_stall = 1'b0;
    mem_valid = 1'b1; mem_rf_we = 1'b1; mem_rd = 5'd3; // both EX & MEM match id_rs1 -> EX_MEM must win
    #1;
    assert (id_fwd_a == FWD_EX_MEM && id_fwd_b == FWD_NONE && id_fwd_c == FWD_NONE) else $fatal(1, "EX-to-EX forwarding priority failed");

    ex_rd = 5'd5; mem_rd = 5'd4; // EX matches id_rd (fwd_c), MEM matches id_rs2 (fwd_b)
    #1;
    assert (id_fwd_a == FWD_NONE && id_fwd_b == FWD_MEM_WB && id_fwd_c == FWD_EX_MEM) else $fatal(1, "MEM-to-EX / mac4 fwd_c forwarding failed");

    // Load-use stall
    ex_mem_read = 1'b1; ex_rd = 5'd3; // matches id_rs1
    #1;
    assert (!pc_en && !if_id_en && id_ex_en && flush_id_ex && !flush_if_id) else
      $fatal(1, "Load-use stall outputs wrong");

    // Branch redirect overrides load-use
    ex_redirect = 1'b1;
    #1;
    assert (pc_en && if_id_en && flush_if_id && flush_id_ex) else
      $fatal(1, "Branch redirect override failed");

    // Multi-cycle EX stall
    ex_redirect = 1'b0; ex_stall = 1'b1;
    #1;
    assert (!pc_en && !if_id_en && !id_ex_en && ex_mem_en && flush_ex_mem) else
      $fatal(1, "EX stall outputs wrong");

    // --- 2. Test mul_unit (all 8 RV32M operations + corner cases) ---
    m_rst = 1'b1; m_start = 1'b0; m_op = MULDIV_MUL; m_a = 32'd0; m_b = 32'd0;
    repeat (2) @(posedge clk);
    @(negedge clk);
    m_rst = 1'b0;

    run_muldiv(MULDIV_MUL,    32'h0000_1234, 32'hFFFF_FFFE, 32'hFFFF_DB98, "MUL");
    run_muldiv(MULDIV_MULH,   32'h8000_0000, 32'h0000_0004, 32'hFFFF_FFFE, "MULH");
    run_muldiv(MULDIV_MULHSU, 32'hFFFF_FFFF, 32'h8000_0000, 32'hFFFF_FFFF, "MULHSU(-1 * 2^31_u)");
    run_muldiv(MULDIV_MULHU,  32'hFFFF_FFFF, 32'hFFFF_FFFF, 32'hFFFF_FFFE, "MULHU(max*max)");

    run_muldiv(MULDIV_DIV,    32'hFFFF_FFEC, 32'h0000_0003, 32'hFFFF_FFFA, "DIV(-20 / 3 = -6)");
    run_muldiv(MULDIV_DIV,    32'h8000_0000, 32'hFFFF_FFFF, 32'h8000_0000, "DIV(overflow)");
    run_muldiv(MULDIV_DIV,    32'h1234_5678, 32'h0000_0000, 32'hFFFF_FFFF, "DIV(div0)");
    run_muldiv(MULDIV_DIVU,   32'hFFFF_FFEC, 32'h0000_0003, 32'h5555_554E, "DIVU");
    run_muldiv(MULDIV_DIVU,   32'h1234_5678, 32'h0000_0000, 32'hFFFF_FFFF, "DIVU(div0)");
    run_muldiv(MULDIV_REM,    32'hFFFF_FFEC, 32'h0000_0003, 32'hFFFF_FFFE, "REM(-20 % 3 = -2)");
    run_muldiv(MULDIV_REM,    32'h8000_0000, 32'hFFFF_FFFF, 32'h0000_0000, "REM(overflow)");
    run_muldiv(MULDIV_REM,    32'h1234_5678, 32'h0000_0000, 32'h1234_5678, "REM(div0)");
    run_muldiv(MULDIV_REMU,   32'hFFFF_FFEC, 32'h0000_0003, 32'h0000_0002, "REMU");
    run_muldiv(MULDIV_REMU,   32'h1234_5678, 32'h0000_0000, 32'h1234_5678, "REMU(div0)");

    $display("[PASS] mul_hazard_tb: hazard_unit and all 8 RV32M ops verified.");
    $finish;
  end

endmodule
