// Concurrent SystemVerilog Assertions (SVA) for Phase 5 Verification
// Bound cleanly onto rv32im_pipe_core and spi_slave without modifying synthesis RTL.
`timescale 1ns/1ps

module rv32_core_sva (
  input logic        clk,
  input logic        rst,
  input logic        imem_en,
  input logic [31:0] imem_addr,
  input logic        dmem_en,
  input logic [3:0]  dmem_we,
  input logic [31:0] dmem_addr,
  input logic [31:0] dmem_wdata,
  input logic        wb_valid,
  input logic [31:0] wb_pc,
  input logic        wb_rf_we,
  input logic [4:0]  wb_rd_addr,
  input logic [31:0] wb_rd_data,
  input logic [4:0]  rf_rs1_addr,
  input logic [4:0]  rf_rs2_addr,
  input logic [4:0]  rf_rs3_addr,
  input logic [31:0] rf_rs1_data,
  input logic [31:0] rf_rs2_data,
  input logic [31:0] rf_rs3_data,
  input logic        load_use_hazard,
  input logic        ex_stall,
  input logic        ex_redirect,
  input logic        pc_en,
  input logic        if_id_en,
  input logic        id_ex_en,
  input logic        ex_mem_en,
  input logic        flush_if_id,
  input logic        flush_id_ex,
  input logic        flush_ex_mem,
  input logic        id_ex_valid
);

  // 1. Hardwired x0 == 0 invariant across all 3 async register file read ports
  property p_x0_rs1_zero;
    @(posedge clk) disable iff (rst)
    (rf_rs1_addr == 5'd0) |-> (rf_rs1_data === 32'd0);
  endproperty
  a_x0_rs1_zero: assert property (p_x0_rs1_zero)
    else $error("[SVA] x0 non-zero on rs1 read port: %h", rf_rs1_data);

  property p_x0_rs2_zero;
    @(posedge clk) disable iff (rst)
    (rf_rs2_addr == 5'd0) |-> (rf_rs2_data === 32'd0);
  endproperty
  a_x0_rs2_zero: assert property (p_x0_rs2_zero)
    else $error("[SVA] x0 non-zero on rs2 read port: %h", rf_rs2_data);

  property p_x0_rs3_zero;
    @(posedge clk) disable iff (rst)
    (rf_rs3_addr == 5'd0) |-> (rf_rs3_data === 32'd0);
  endproperty
  a_x0_rs3_zero: assert property (p_x0_rs3_zero)
    else $error("[SVA] x0 non-zero on rs3 (mac4.s8 acc) read port: %h", rf_rs3_data);

  // 2. Load-use stall protocol check (holds IF/ID, injects NOP bubble into ID/EX for next cycle)
  property p_load_use_stall_ctrl;
    @(posedge clk) disable iff (rst)
    (load_use_hazard && !ex_stall && !ex_redirect)
      |-> (!pc_en && !if_id_en && id_ex_en && flush_id_ex && !flush_if_id && !flush_ex_mem);
  endproperty
  a_load_use_stall_ctrl: assert property (p_load_use_stall_ctrl)
    else $error("[SVA] Load-use stall control signal violation");

  property p_load_use_injects_nop_bubble;
    @(posedge clk) disable iff (rst)
    (load_use_hazard && !ex_stall && !ex_redirect) |=> !id_ex_valid;
  endproperty
  a_load_use_injects_nop_bubble: assert property (p_load_use_injects_nop_bubble)
    else $error("[SVA] Load-use hazard did not clear ID/EX.valid on following cycle");

  // 3. EX redirect & multi-cycle stall pipeline invariants
  property p_ex_redirect_flush;
    @(posedge clk) disable iff (rst)
    (ex_redirect && !ex_stall) |-> (flush_if_id && flush_id_ex && pc_en && if_id_en && id_ex_en);
  endproperty
  a_ex_redirect_flush: assert property (p_ex_redirect_flush)
    else $error("[SVA] Branch/Jump redirect failed to flush IF/ID and ID/EX");

  property p_ex_stall_freeze;
    @(posedge clk) disable iff (rst)
    ex_stall |-> (!pc_en && !if_id_en && !id_ex_en && flush_ex_mem && ex_mem_en);
  endproperty
  a_ex_stall_freeze: assert property (p_ex_stall_freeze)
    else $error("[SVA] Multi-cycle EX stall failed to hold upstream pipeline");

  // 4. X-propagation checks on fetch, memory, and retired writeback
  property p_no_x_imem;
    @(posedge clk) disable iff (rst)
    imem_en |-> (!$isunknown(imem_addr) && (imem_addr[1:0] == 2'b00));
  endproperty
  a_no_x_imem: assert property (p_no_x_imem)
    else $error("[SVA] X or misaligned imem_addr=%h", imem_addr);

  property p_no_x_dmem;
    @(posedge clk) disable iff (rst)
    dmem_en |-> (!$isunknown(dmem_addr) && !$isunknown(dmem_we) &&
                 (!(|dmem_we) || (!$isunknown(dmem_wdata) &&
                   (dmem_we inside {4'b0001,4'b0010,4'b0100,4'b1000,4'b0011,4'b1100,4'b1111}))));
  endproperty
  a_no_x_dmem: assert property (p_no_x_dmem)
    else $error("[SVA] Invalid/X dmem transaction: addr=%h we=%b wdata=%h",
                dmem_addr, dmem_we, dmem_wdata);

  property p_no_x_wb;
    @(posedge clk) disable iff (rst)
    wb_valid |-> (!$isunknown(wb_pc) && !$isunknown(wb_rf_we) &&
                  (!wb_rf_we || (!$isunknown(wb_rd_addr) && !$isunknown(wb_rd_data))));
  endproperty
  a_no_x_wb: assert property (p_no_x_wb)
    else $error("[SVA] X detected at WB retirement: pc=%h rf_we=%b rd=%0d data=%h",
                wb_pc, wb_rf_we, wb_rd_addr, wb_rd_data);

endmodule

module spi_cdc_sva (
  input logic        clk_sys,
  input logic        rst_sys,
  input logic        cs_active,
  input logic        cs_fall,
  input logic        sclk_rise,
  input logic        sclk_fall,
  input logic        spi_miso,
  input logic        spi_done_irq,
  input logic        spi_done,
  input logic        dram_en_b,
  input logic [3:0]  dram_we_b,
  input logic [13:0] dram_addr_b,
  input logic [31:0] dram_wdata_b
);

  // 1. CDC edge-detector single-cycle pulse invariants
  property p_cs_fall_1cyc;
    @(posedge clk_sys) disable iff (rst_sys)
    cs_fall |=> !cs_fall;
  endproperty
  a_cs_fall_1cyc: assert property (p_cs_fall_1cyc)
    else $error("[SVA] cs_fall pulse exceeded 1 clk_sys cycle");

  property p_sclk_rise_1cyc;
    @(posedge clk_sys) disable iff (rst_sys)
    sclk_rise |=> !sclk_rise;
  endproperty
  a_sclk_rise_1cyc: assert property (p_sclk_rise_1cyc)
    else $error("[SVA] sclk_rise pulse exceeded 1 clk_sys cycle");

  property p_sclk_fall_1cyc;
    @(posedge clk_sys) disable iff (rst_sys)
    sclk_fall |=> !sclk_fall;
  endproperty
  a_sclk_fall_1cyc: assert property (p_sclk_fall_1cyc)
    else $error("[SVA] sclk_fall pulse exceeded 1 clk_sys cycle");

  property p_sclk_edges_mutex;
    @(posedge clk_sys) disable iff (rst_sys)
    !(sclk_rise && sclk_fall);
  endproperty
  a_sclk_edges_mutex: assert property (p_sclk_edges_mutex)
    else $error("[SVA] sclk_rise and sclk_fall asserted simultaneously");

  // 2. CS_n framing & DRAM Port B integrity checks
  property p_miso_idle_zero;
    @(posedge clk_sys) disable iff (rst_sys)
    !cs_active |-> (spi_miso === 1'b0);
  endproperty
  a_miso_idle_zero: assert property (p_miso_idle_zero)
    else $error("[SVA] spi_miso non-zero while CS_n is deasserted");

  property p_spi_dram_we_1hot;
    @(posedge clk_sys) disable iff (rst_sys)
    (dram_en_b && (|dram_we_b)) |-> ($onehot(dram_we_b) && !$isunknown(dram_addr_b) && !$isunknown(dram_wdata_b));
  endproperty
  a_spi_dram_we_1hot: assert property (p_spi_dram_we_1hot)
    else $error("[SVA] Non-1-hot or X SPI DRAM write: we=%b addr=%h", dram_we_b, dram_addr_b);

  property p_spi_irq_clean;
    @(posedge clk_sys) disable iff (rst_sys)
    (!$isunknown(spi_done_irq) && (spi_done_irq === spi_done));
  endproperty
  a_spi_irq_clean: assert property (p_spi_irq_clean)
    else $error("[SVA] spi_done_irq mismatch with internal done_q");

endmodule

// Bind blocks attached automatically during Phase 5 verification
bind rv32im_pipe_core rv32_core_sva u_rv32_sva (
  .clk             (clk),
  .rst             (rst),
  .imem_en         (imem_en),
  .imem_addr       (imem_addr),
  .dmem_en         (dmem_en),
  .dmem_we         (dmem_we),
  .dmem_addr       (dmem_addr),
  .dmem_wdata      (dmem_wdata),
  .wb_valid        (wb_valid),
  .wb_pc           (wb_pc),
  .wb_rf_we        (wb_rf_we),
  .wb_rd_addr      (wb_rd_addr),
  .wb_rd_data      (wb_rd_data),
  .rf_rs1_addr     (id_rs1_addr),
  .rf_rs2_addr     (id_rs2_addr),
  .rf_rs3_addr     (id_rd_addr),
  .rf_rs1_data     (id_rs1_data),
  .rf_rs2_data     (id_rs2_data),
  .rf_rs3_data     (id_rs3_data),
  .load_use_hazard (u_hazard_unit.load_use_hazard),
  .ex_stall        (ex_stall),
  .ex_redirect     (ex_redirect),
  .pc_en           (pc_en),
  .if_id_en        (if_id_en),
  .id_ex_en        (id_ex_en),
  .ex_mem_en       (ex_mem_en),
  .flush_if_id     (flush_if_id),
  .flush_id_ex     (flush_id_ex),
  .flush_ex_mem    (flush_ex_mem),
  .id_ex_valid     (id_ex_q.valid)
);

bind spi_slave spi_cdc_sva u_spi_sva (
  .clk_sys      (clk_sys),
  .rst_sys      (rst_sys),
  .cs_active    (cs_active),
  .cs_fall      (cs_fall),
  .sclk_rise    (sclk_rise),
  .sclk_fall    (sclk_fall),
  .spi_miso     (spi_miso),
  .spi_done_irq (spi_done_irq),
  .spi_done     (spi_done),
  .dram_en_b    (dram_en_b),
  .dram_we_b    (dram_we_b),
  .dram_addr_b  (dram_addr_b),
  .dram_wdata_b (dram_wdata_b)
);
