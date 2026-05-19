// Phase 5 UVM Virtual Interfaces for RV32IM+mac4.s8 Core & SPI Slave
`timescale 1ns/1ps

interface rv32_pipe_if (input logic clk);
  import rv32_pkg::*;

  logic        rst;
  logic        load_start;
  logic        load_we;
  logic [12:0] load_addr;   // Word index into 32KB IRAM
  logic [31:0] load_wdata;
  logic        load_done;

  // Retirement & memory observability
  logic        wb_valid;
  logic [31:0] wb_pc;
  logic        wb_rf_we;
  logic [4:0]  wb_rd_addr;
  logic [31:0] wb_rd_data;
  logic        dbg_halt;
  logic        dbg_illegal;

  logic        dmem_en;
  logic [3:0]  dmem_we;
  logic [31:0] dmem_addr;
  logic [31:0] dmem_wdata;

  // Internal pipeline hazard / forwarding observation (connected in tb_top)
  logic        ex_valid;
  logic [6:0]  id_opcode;
  logic [2:0]  id_funct3;
  logic        id_is_mac4;
  logic        id_is_muldiv;
  fwd_sel_e    ex_fwd_a;
  fwd_sel_e    ex_fwd_b;
  fwd_sel_e    ex_fwd_c;
  logic        pc_en;
  logic        ex_stall;
  logic        ex_redirect;
  logic        flush_id_ex;
endinterface

interface spi_pin_if (input logic clk_sys);
  logic       rst_sys;
  logic       spi_cs_n;
  logic       spi_sclk;
  logic       spi_mosi;
  logic       spi_miso;
  logic       spi_done_irq;
  logic       cpu_done_set;
  logic       cpu_done_clr;
  logic       spi_start_req;
  logic       spi_mode_simd;
  logic       spi_busy;
  logic [7:0] spi_rx_count;
  logic [2:0] spi_fsm_state;
endinterface
