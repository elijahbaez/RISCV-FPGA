// RV32IM + AI-SIMD 32x32-bit Register File (x0 hardwired to 0)
// 3 asynchronous read ports (rs1, rs2, rs3/rd_acc), 1 synchronous write port
`timescale 1ns/1ps

module regfile #(
  parameter bit BYPASS_WB = 1'b0
) (
  input  logic        clk,
  input  logic        rst,
  input  logic        we,
  input  logic [4:0]  rd_addr,
  input  logic [31:0] rd_data,
  input  logic [4:0]  rs1_addr,
  input  logic [4:0]  rs2_addr,
  input  logic [4:0]  rs3_addr,
  output logic [31:0] rs1_data,
  output logic [31:0] rs2_data,
  output logic [31:0] rs3_data
);

  logic [31:0] regs [1:31];

  always_ff @(posedge clk) begin
    if (rst) begin
      for (int i = 1; i < 32; i++) begin
        regs[i] <= 32'd0;
      end
    end else if (we && (rd_addr != 5'd0)) begin
      regs[rd_addr] <= rd_data;
    end
  end

  always_comb begin
    if (rs1_addr == 5'd0) begin
      rs1_data = 32'd0;
    end else if (BYPASS_WB && we && (rd_addr == rs1_addr)) begin
      rs1_data = rd_data;
    end else begin
      rs1_data = regs[rs1_addr];
    end

    if (rs2_addr == 5'd0) begin
      rs2_data = 32'd0;
    end else if (BYPASS_WB && we && (rd_addr == rs2_addr)) begin
      rs2_data = rd_data;
    end else begin
      rs2_data = regs[rs2_addr];
    end

    if (rs3_addr == 5'd0) begin
      rs3_data = 32'd0;
    end else if (BYPASS_WB && we && (rd_addr == rs3_addr)) begin
      rs3_data = rd_data;
    end else begin
      rs3_data = regs[rs3_addr];
    end
  end

endmodule
