// Self-checking RV32I core + IRAM + DRAM ISA verification testbench
`timescale 1ns/1ps
module rv32i_core_tb;
  import rv32_pkg::*;

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  logic rst;

  // Core <-> IRAM
  logic        imem_en;
  logic [31:0] imem_addr;
  logic [31:0] imem_rdata, imem_rdata_b;

  // Core <-> DRAM
  logic        dmem_en;
  logic [3:0]  dmem_we;
  logic [31:0] dmem_addr;
  logic [31:0] dmem_wdata;
  logic [31:0] dmem_rdata;
  logic [31:0] dram_rdata_b;

  // Debug
  logic [31:0] dbg_pc, dbg_instr;
  logic        dbg_halt, dbg_illegal;

  iram #(
    .DEPTH_WORDS (8192),
    .INIT_FILE   ("sim/unit/rv32i_isa_test.hex")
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

  rv32i_core u_core (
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
    .dbg_pc      (dbg_pc),
    .dbg_instr   (dbg_instr),
    .dbg_halt    (dbg_halt),
    .dbg_illegal (dbg_illegal)
  );

  // Silence unused upper/lower address bits in Verilator -Wall
  logic _unused_bits;
  assign _unused_bits = &{1'b0, imem_addr[31:15], imem_addr[1:0], imem_rdata_b, dmem_addr[27:16], dmem_addr[1:0], dram_rdata_b, dbg_pc[0], dbg_instr[0]};

  int cycles = 0;

  initial begin
    $dumpfile("sim/unit/rv32i_core_tb.vcd");
    $dumpvars(0, rv32i_core_tb);

    rst = 1'b1;
    repeat (3) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;

    while (!dbg_halt && cycles < 500) begin
      @(posedge clk);
      #1;
      assert (!dbg_illegal) else
        $fatal(1, "Illegal instruction at PC=%h instr=%h", dbg_pc, dbg_instr);
      cycles++;
    end

    assert (dbg_halt) else $fatal(1, "Timeout waiting for EBREAK halt after %0d cycles", cycles);

    // Check signature words written to DRAM by test program
    assert (u_dram.mem[0] === 32'h600D_CAFE) else
      $fatal(1, "ISA test status mismatch: mem[0]=%h (expected 600DCAFE), fail_id=%0d", u_dram.mem[0], u_dram.mem[1]);
    assert (u_dram.mem[2] === 32'hFFFF_FF80) else
      $fatal(1, "LB sign-ext mismatch: mem[2]=%h", u_dram.mem[2]);
    assert (u_dram.mem[3] === 32'h0000_0080) else
      $fatal(1, "LBU zero-ext mismatch: mem[3]=%h", u_dram.mem[3]);
    assert (u_dram.mem[4] === 32'hFFFF_8001) else
      $fatal(1, "LH sign-ext mismatch: mem[4]=%h", u_dram.mem[4]);
    assert (u_dram.mem[5] === 32'h0000_8001) else
      $fatal(1, "LHU zero-ext mismatch: mem[5]=%h", u_dram.mem[5]);
    assert (u_dram.mem[6] === 32'h1234_ABCD) else
      $fatal(1, "SH/SB merge mismatch: mem[6]=%h", u_dram.mem[6]);

    $display("[PASS] rv32i_core_tb: All RV32I ISA checks passed in %0d cycles!", cycles);
    $finish;
  end

endmodule
