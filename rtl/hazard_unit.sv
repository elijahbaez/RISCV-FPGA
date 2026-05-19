// 5-Stage Pipeline Hazard Unit (with 3rd accumulator operand forwarding for mac4.s8)
`timescale 1ns/1ps

module hazard_unit
  import rv32_pkg::*;
(
  // ID stage hazard inputs
  input  logic       id_valid,
  input  logic [4:0] id_rs1_addr,
  input  logic [4:0] id_rs2_addr,
  input  logic [4:0] id_rd_addr,
  input  logic       id_uses_rs1,
  input  logic       id_uses_rs2,
  input  logic       id_uses_rd,

  // EX stage inputs (ID/EX register)
  input  logic       ex_valid,
  input  logic       ex_rf_we,
  input  logic [4:0] ex_rd_addr,
  input  logic       ex_mem_read,
  input  logic       ex_redirect,
  input  logic       ex_stall,

  // MEM stage inputs (EX/MEM register)
  input  logic       mem_valid,
  input  logic       mem_rf_we,
  input  logic [4:0] mem_rd_addr,

  // Pre-computed forwarding selects (registered into ID/EX for next-cycle EX stage)
  output fwd_sel_e   id_fwd_a,
  output fwd_sel_e   id_fwd_b,
  output fwd_sel_e   id_fwd_c,

  // Stall & flush outputs
  output logic       pc_en,
  output logic       if_id_en,
  output logic       id_ex_en,
  output logic       ex_mem_en,
  output logic       flush_if_id,
  output logic       flush_id_ex,
  output logic       flush_ex_mem
);

  logic load_use_hazard;

  // Next-cycle EX operand A forwarding
  always_comb begin
    if (ex_valid && ex_rf_we && (ex_rd_addr != 5'd0) && (ex_rd_addr == id_rs1_addr)) begin
      id_fwd_a = FWD_EX_MEM;
    end else if (mem_valid && mem_rf_we && (mem_rd_addr != 5'd0) && (mem_rd_addr == id_rs1_addr)) begin
      id_fwd_a = FWD_MEM_WB;
    end else begin
      id_fwd_a = FWD_NONE;
    end
  end

  // Next-cycle EX operand B forwarding
  always_comb begin
    if (ex_valid && ex_rf_we && (ex_rd_addr != 5'd0) && (ex_rd_addr == id_rs2_addr)) begin
      id_fwd_b = FWD_EX_MEM;
    end else if (mem_valid && mem_rf_we && (mem_rd_addr != 5'd0) && (mem_rd_addr == id_rs2_addr)) begin
      id_fwd_b = FWD_MEM_WB;
    end else begin
      id_fwd_b = FWD_NONE;
    end
  end

  // Next-cycle EX accumulator operand C (rd) forwarding for mac4.s8
  always_comb begin
    if (ex_valid && ex_rf_we && (ex_rd_addr != 5'd0) && (ex_rd_addr == id_rd_addr)) begin
      id_fwd_c = FWD_EX_MEM;
    end else if (mem_valid && mem_rf_we && (mem_rd_addr != 5'd0) && (mem_rd_addr == id_rd_addr)) begin
      id_fwd_c = FWD_MEM_WB;
    end else begin
      id_fwd_c = FWD_NONE;
    end
  end

  // 1-cycle load-use hazard detection
  assign load_use_hazard =
    ex_valid && ex_mem_read && (ex_rd_addr != 5'd0) && id_valid &&
    ((id_uses_rs1 && (id_rs1_addr == ex_rd_addr)) ||
     (id_uses_rs2 && (id_rs2_addr == ex_rd_addr)) ||
     (id_uses_rd  && (id_rd_addr  == ex_rd_addr)));

  // Stall & Flush control (Priority: ex_stall > ex_redirect > load_use_hazard)
  always_comb begin
    pc_en        = 1'b1;
    if_id_en     = 1'b1;
    id_ex_en     = 1'b1;
    ex_mem_en    = 1'b1;
    flush_if_id  = 1'b0;
    flush_id_ex  = 1'b0;
    flush_ex_mem = 1'b0;

    if (ex_stall) begin
      pc_en        = 1'b0;
      if_id_en     = 1'b0;
      id_ex_en     = 1'b0;
      flush_ex_mem = 1'b1;
    end else if (ex_redirect) begin
      flush_if_id  = 1'b1;
      flush_id_ex  = 1'b1;
    end else if (load_use_hazard) begin
      pc_en        = 1'b0;
      if_id_en     = 1'b0;
      flush_id_ex  = 1'b1;
    end
  end

endmodule
