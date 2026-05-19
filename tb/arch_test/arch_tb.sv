// Official riscv-arch-test RV32I/M compliance testbench
// Simulates rv32im_pipe_core with 4MB synchronous 1-cycle unified BRAM at 0x8000_0000
`timescale 1ns/1ps
module arch_tb;
  import rv32_pkg::*;

  localparam int MEM_WORDS = 1048576; // 4 MB (0x8000_0000 - 0x803F_FFFF)

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  logic rst;

  logic        imem_en;
  logic [31:0] imem_addr, imem_rdata;

  logic        dmem_en;
  logic [3:0]  dmem_we;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;

  logic        wb_valid, wb_rf_we, dbg_halt, dbg_illegal;
  logic [31:0] wb_pc, wb_rd_data;
  logic [4:0]  wb_rd_addr;

  // 4 MB unified synchronous 1-cycle memory array (mimics BRAM read/write timing)
  logic [31:0] mem [0:MEM_WORDS-1];

  wire [19:0] imem_waddr = imem_addr[21:2];
  wire [19:0] dmem_waddr = dmem_addr[21:2];
  wire        dmem_is_ram  = (dmem_addr[31:22] == 10'b1000_0000_00);
  wire        dmem_is_uart = (dmem_addr == 32'h1000_0000);
  wire        dmem_is_exit = (dmem_addr == 32'h0010_0000);

  // Synchronous instruction read (matches iram.sv)
  always_ff @(posedge clk) begin
    if (imem_en) begin
      imem_rdata <= mem[imem_waddr];
    end
  end

  // Synchronous data read/write (matches dram.sv READ_FIRST)
  always_ff @(posedge clk) begin
    if (dmem_en && dmem_is_ram) begin
      for (int i = 0; i < 4; i++) begin
        if (dmem_we[i]) begin
          mem[dmem_waddr][i*8 +: 8] <= dmem_wdata[i*8 +: 8];
        end
      end
      dmem_rdata <= mem[dmem_waddr];
    end
  end

  rv32im_pipe_core #(
    .RESET_ADDR (32'h8000_0000)
  ) u_core (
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
    imem_addr[31:22], imem_addr[1:0],
    dmem_addr[1:0],
    wb_valid, wb_pc, wb_rf_we, wb_rd_addr, wb_rd_data
  };

  integer sig_fd = 0;
  string  hex_file = "";
  string  sig_file = "";
  int     cycles = 0;
  bit     test_done = 1'b0;

  // Capture UART signature output & SiFive exit trigger
  always_ff @(posedge clk) begin
    if (!rst && dmem_en && (|dmem_we)) begin
      if (dmem_is_uart && dmem_we[0]) begin
        if (sig_fd != 0) begin
          $fwrite(sig_fd, "%c", dmem_wdata[7:0]);
        end
      end
      if (dmem_is_exit && dmem_wdata == 32'h0000_5555) begin
        test_done <= 1'b1;
      end
    end
  end

  initial begin
    if (!$value$plusargs("HEX=%s", hex_file)) begin
      $fatal(1, "Missing +HEX=<file.hex>");
    end
    if ($value$plusargs("SIG=%s", sig_file)) begin
      sig_fd = $fopen(sig_file, "w");
      if (sig_fd == 0) $fatal(1, "Failed to open signature output file %s", sig_file);
    end

    for (int i = 0; i < MEM_WORDS; i++) begin
      mem[i] = 32'd0;
    end
    $readmemh(hex_file, mem);

    rst = 1'b1;
    repeat (4) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;

    while (!test_done && !dbg_halt && cycles < 500000) begin
      @(posedge clk);
      #1;
      if (dbg_illegal) begin
        $fatal(1, "Illegal instruction retired at PC=%h in %s", wb_pc, hex_file);
      end
      cycles++;
    end

    if (!test_done && !dbg_halt) begin
      $fatal(1, "Timeout after %0d cycles in %s", cycles, hex_file);
    end

    if (sig_fd != 0) begin
      $fclose(sig_fd);
    end
    $finish;
  end

endmodule
