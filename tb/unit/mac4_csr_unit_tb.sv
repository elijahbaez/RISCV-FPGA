// Unit testbench for mac4_unit.sv and csr_unit.sv
`timescale 1ns/1ps
module mac4_csr_unit_tb;

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  // mac4_unit
  logic        rst;
  logic        mac_start, mac_stall, mac_done;
  logic [31:0] op_a, op_b, acc_in, mac_res;
  mac4_unit u_mac4 (
    .clk(clk), .rst(rst), .start(mac_start),
    .op_a(op_a), .op_b(op_b), .acc_in(acc_in),
    .stall(mac_stall), .done(mac_done), .result(mac_res)
  );

  // csr_unit
  logic        halt, instret_inc;
  logic        csr_en, csr_we_req;
  logic [1:0]  csr_op;
  logic [11:0] csr_addr;
  logic [31:0] csr_wdata, csr_rdata;

  csr_unit u_csr (
    .clk(clk), .rst(rst), .halt(halt), .instret_inc(instret_inc),
    .csr_en(csr_en), .csr_op(csr_op), .csr_addr(csr_addr),
    .csr_wdata(csr_wdata), .csr_we_req(csr_we_req), .csr_rdata(csr_rdata)
  );

  task automatic run_mac4(
    input logic [31:0] a,
    input logic [31:0] b,
    input logic [31:0] acc,
    input logic [31:0] expected,
    input string name
  );
    @(negedge clk);
    op_a      = a;
    op_b      = b;
    acc_in    = acc;
    mac_start = 1'b1;
    #1;
    assert (mac_stall === 1'b1 && mac_done === 1'b0) else $fatal(1, "%s: expected stall=1", name);
    @(posedge clk); #1;
    assert (mac_done === 1'b1 && mac_stall === 1'b0) else $fatal(1, "%s: expected done=1", name);
    assert (mac_res === expected) else $fatal(1, "%s: got %0d, expected %0d", name, $signed(mac_res), $signed(expected));
    @(negedge clk);
    mac_start = 1'b0;
  endtask

  initial begin
    rst = 1'b1; mac_start = 1'b0; op_a = 32'd0; op_b = 32'd0; acc_in = 32'd0;
    halt = 1'b0; instret_inc = 1'b0;
    csr_en = 1'b0; csr_we_req = 1'b0; csr_op = 2'b10; csr_addr = 12'hB00; csr_wdata = 32'd0;
    repeat (2) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;

    // 1. Test mac4_unit
    run_mac4(32'h04_03_02_01, 32'h08_07_06_05, 32'd100, 32'd170, "mac4 pos");
    run_mac4(32'h80_80_80_80, 32'h80_80_80_80, 32'd0,   32'd65536, "mac4 -128*-128");
    run_mac4(32'h80_80_80_80, 32'h7F_7F_7F_7F, 32'd500, -32'sd64524, "mac4 -128*127");
    run_mac4(32'hFF_02_FE_03, 32'h04_FB_05_FA, -32'sd10, -32'sd52, "mac4 mixed");

    // 2. Test csr_unit (note reset released above, 8 cycles already elapsed during mac4 tests)
    begin
      logic [31:0] c0, c1;
      @(negedge clk);
      csr_addr = 12'hB00; #1; c0 = csr_rdata;
      instret_inc = 1'b1; repeat (3) @(posedge clk);
      @(negedge clk);
      instret_inc = 1'b0; repeat (2) @(posedge clk);
      #1;
      csr_addr = 12'hB00; #1; c1 = csr_rdata;
      assert (c1 === c0 + 32'd5) else $fatal(1, "mcycle delta expected 5, got %0d", c1 - c0);
      csr_addr = 12'hB02; #1;
      assert (csr_rdata === 32'd3) else $fatal(1, "minstret expected 3, got %0d", csr_rdata);

      // Halt stops mcycle
      @(negedge clk); halt = 1'b1;
      @(posedge clk); #1;
      csr_addr = 12'hB00; #1;
      assert (csr_rdata === c1) else $fatal(1, "mcycle incremented while halted");

      // CSRRW write to mcycleh (0xB80) & read back via cycleh (0xC80)
      @(negedge clk);
      csr_en = 1'b1; csr_we_req = 1'b1; csr_op = 2'b01; csr_addr = 12'hB80; csr_wdata = 32'h1234_5678;
      @(posedge clk); #1;
      csr_en = 1'b0; csr_we_req = 1'b0; csr_addr = 12'hC80; #1;
      assert (csr_rdata === 32'h1234_5678) else $fatal(1, "mcycleh write/read failed: %h", csr_rdata);
    end

    $display("[PASS] mac4_csr_unit_tb: mac4_unit and csr_unit verified.");
    $finish;
  end

endmodule
