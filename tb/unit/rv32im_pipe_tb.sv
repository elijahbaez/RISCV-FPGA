// Self-checking testbench for 5-stage pipelined rv32im_pipe_core
`timescale 1ns/1ps
module rv32im_pipe_tb;
  import rv32_pkg::*;

  parameter string HEX_FILE = "sim/unit/rv32im_hazard_test.hex";
  parameter logic [31:0] EXPECTED_MAGIC = 32'h600D_F00D;

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  logic rst;

  logic        imem_en;
  logic [31:0] imem_addr, imem_rdata, imem_rdata_b;

  logic        dmem_en;
  logic [3:0]  dmem_we;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata, dram_rdata_b;

  logic        wb_valid, wb_rf_we, dbg_halt, dbg_illegal;
  logic [31:0] wb_pc, wb_rd_data;
  logic [4:0]  wb_rd_addr;

  iram #(
    .DEPTH_WORDS (8192),
    .INIT_FILE   (HEX_FILE)
  ) u_iram (
    .clk     (clk),
    .en      (imem_en),
    .addr    (imem_addr[14:2]),
    .rdata   (imem_rdata),
    .en_b    (1'b0),
    .addr_b  (13'd0),
    .rdata_b (imem_rdata_b)
  );

  dram #(
    .DEPTH_WORDS (16384),
    .INIT_FILE   ("")
  ) u_dram (
    .clk     (clk),
    .en_a    (dmem_en && (dmem_addr[31:28] == 4'h1)),
    .we_a    (dmem_we),
    .addr_a  (dmem_addr[15:2]),
    .wdata_a (dmem_wdata),
    .rdata_a (dmem_rdata),
    .en_b    (1'b0),
    .we_b    (4'b0000),
    .addr_b  (14'd0),
    .wdata_b (32'd0),
    .rdata_b (dram_rdata_b)
  );

  rv32im_pipe_core u_core (
    .clk         (clk),
    .rst         (rst),
    .imem_en     (imem_en),
    .imem_addr   (imem_addr),
    .imem_rdata  (imem_rdata),
    .dmem_en     (dmem_en),
    .dmem_we     (dmem_we),
    .dmem_addr   (dmem_addr),
    .dmem_wdata  (dmem_wdata),
    .dmem_rdata  (dmem_rdata),
    .wb_valid    (wb_valid),
    .wb_pc       (wb_pc),
    .wb_rf_we    (wb_rf_we),
    .wb_rd_addr  (wb_rd_addr),
    .wb_rd_data  (wb_rd_data),
    .dbg_halt    (dbg_halt),
    .dbg_illegal (dbg_illegal)
  );

  logic _unused_bits;
  assign _unused_bits = &{
    1'b0,
    imem_addr[31:15], imem_addr[1:0],
    imem_rdata_b,
    dmem_addr[27:16], dmem_addr[1:0],
    dram_rdata_b,
    wb_valid, wb_pc, wb_rf_we, wb_rd_addr, wb_rd_data
  };

  int cycles = 0;

  string hex_file = HEX_FILE;
  logic [31:0] expected_magic = EXPECTED_MAGIC;

  initial begin
`ifdef VERILATOR
    $dumpfile("sim/unit/rv32im_pipe_tb.vcd");
    $dumpvars(0, rv32im_pipe_tb);
`endif
    void'($value$plusargs("HEX=%s", hex_file));
    void'($value$plusargs("MAGIC=%h", expected_magic));
    $readmemh(hex_file, u_iram.mem);

    rst = 1'b1;
    repeat (4) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;

    while (!dbg_halt && cycles < 1000) begin
      @(posedge clk);
      #1;
      assert (!dbg_illegal) else $fatal(1, "Illegal instruction retired at PC=%h", wb_pc);
      cycles++;
    end

    assert (dbg_halt) else $fatal(1, "Timeout waiting for EBREAK halt after %0d cycles", cycles);
    assert (u_dram.mem[0] === expected_magic) else
      $fatal(1, "Pipeline test failed: mem[0]=%h (expected %h)", u_dram.mem[0], expected_magic);

    $display("[PASS] rv32im_pipe_tb (%s): passed in %0d cycles (mem[0]=%h)!",
             hex_file, cycles, u_dram.mem[0]);
    $finish;
  end

endmodule
