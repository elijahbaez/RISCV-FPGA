// Phase 5 UVM + SVA Top-Level Testbench
// Exercises rv32im_pipe_core + dual-port dram + spi_slave under constrained-random UVM + SVA bind.
`timescale 1ns/1ps

module rv32_uvm_tb_top;
  import uvm_pkg::*;
  import rv32_pkg::*;
  import rv32_uvm_pkg::*;
  `include "uvm_macros.svh"

  logic clk = 1'b0;
  initial forever #5 clk = ~clk; // 100 MHz

  rv32_pipe_if vif (clk);
  spi_pin_if   svif (clk);

  // Core memory buses
  logic        imem_en;
  logic [31:0] imem_addr, imem_rdata;
  logic        dmem_en;
  logic [3:0]  dmem_we;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;

  // Dual-port 32 KB testbench IRAM (Port A = UVM driver write/clear, Port B = CPU IF fetch)
  logic [31:0] iram_mem [0:8191];
  always_ff @(posedge clk) begin
    if (vif.load_start) begin
      for (int i = 0; i < 8192; i++) iram_mem[i] <= INSTR_NOP;
    end else if (vif.load_we) begin
      iram_mem[vif.load_addr] <= vif.load_wdata;
    end
    if (imem_en) begin
      imem_rdata <= iram_mem[imem_addr[14:2]];
    end
  end

  // True Dual-Port 64 KB DRAM (Port A = CPU, Port B = SPI Slave)
  logic        spi_dram_en_b;
  logic [3:0]  spi_dram_we_b;
  logic [13:0] spi_dram_addr_b;
  logic [31:0] spi_dram_wdata_b, dram_rdata_b;

  dram #(
    .DEPTH_WORDS (16384),
    .INIT_FILE   ("")
  ) u_dram (
    .clk     (clk),
    .en_a    (dmem_en),
    .we_a    (dmem_we),
    .addr_a  (dmem_addr[15:2]),
    .wdata_a (dmem_wdata),
    .rdata_a (dmem_rdata),
    .en_b    (spi_dram_en_b),
    .we_b    (spi_dram_we_b),
    .addr_b  (spi_dram_addr_b),
    .wdata_b (spi_dram_wdata_b),
    .rdata_b (dram_rdata_b)
  );

  // DUT 1: 5-Stage Pipelined RV32IM + mac4.s8 Core
  rv32im_pipe_core #(
    .RESET_ADDR (32'h0000_0000)
  ) u_core (
    .clk         (clk),
    .rst         (vif.rst),
    .imem_en     (imem_en),
    .imem_addr   (imem_addr),
    .imem_rdata  (imem_rdata),
    .dmem_en     (dmem_en),
    .dmem_we     (dmem_we),
    .dmem_addr   (dmem_addr),
    .dmem_wdata  (dmem_wdata),
    .dmem_rdata  (dmem_rdata),
    .wb_valid    (vif.wb_valid),
    .wb_pc       (vif.wb_pc),
    .wb_rf_we    (vif.wb_rf_we),
    .wb_rd_addr  (vif.wb_rd_addr),
    .wb_rd_data  (vif.wb_rd_data),
    .dbg_halt    (vif.dbg_halt),
    .dbg_illegal (vif.dbg_illegal)
  );

  // DUT 2: Asynchronous Mode-0 SPI Slave + 2-FF CDC Bridge
  spi_slave u_spi_slave (
    .clk_sys       (clk),
    .rst_sys       (svif.rst_sys),
    .spi_cs_n      (svif.spi_cs_n),
    .spi_sclk      (svif.spi_sclk),
    .spi_mosi      (svif.spi_mosi),
    .spi_miso      (svif.spi_miso),
    .spi_done_irq  (svif.spi_done_irq),
    .dram_en_b     (spi_dram_en_b),
    .dram_we_b     (spi_dram_we_b),
    .dram_addr_b   (spi_dram_addr_b),
    .dram_wdata_b  (spi_dram_wdata_b),
    .dram_rdata_b  (dram_rdata_b),
    .cpu_done_set  (svif.cpu_done_set),
    .cpu_done_clr  (svif.cpu_done_clr),
    .spi_start_req (svif.spi_start_req),
    .spi_mode_simd (svif.spi_mode_simd),
    .spi_busy      (svif.spi_busy),
    .spi_done      (),
    .spi_rx_count  (svif.spi_rx_count)
  );

  // Wire pipeline observability probes into UVM monitor interface
  assign vif.dmem_en      = dmem_en;
  assign vif.dmem_we      = dmem_we;
  assign vif.dmem_addr    = dmem_addr;
  assign vif.dmem_wdata   = dmem_wdata;
  assign vif.ex_valid     = u_core.id_ex_q.valid;
  assign vif.id_opcode    = u_core.id_opcode;
  assign vif.id_funct3    = u_core.id_funct3;
  assign vif.id_is_mac4   = u_core.id_is_mac4;
  assign vif.id_is_muldiv = u_core.id_is_muldiv;
  assign vif.ex_fwd_a     = u_core.id_ex_q.fwd_a;
  assign vif.ex_fwd_b     = u_core.id_ex_q.fwd_b;
  assign vif.ex_fwd_c     = u_core.id_ex_q.fwd_c;
  assign vif.pc_en        = u_core.pc_en;
  assign vif.ex_stall     = u_core.ex_stall;
  assign vif.ex_redirect  = u_core.ex_redirect;
  assign vif.flush_id_ex  = u_core.flush_id_ex;
  assign svif.spi_fsm_state = 3'(u_spi_slave.state_q);

  initial begin
    uvm_config_db#(virtual rv32_pipe_if)::set(null, "*", "vif",  vif);
    uvm_config_db#(virtual spi_pin_if)::set  (null, "*", "svif", svif);
    run_test("rv32_stress_test");
  end

endmodule
