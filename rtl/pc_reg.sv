// 32-bit Program Counter register with synchronous reset and enable
`timescale 1ns/1ps

module pc_reg #(
  parameter logic [31:0] RESET_ADDR = 32'h0000_0000
) (
  input  logic        clk,
  input  logic        rst,
  input  logic        en,
  input  logic [31:0] pc_next,
  output logic [31:0] pc
);

  always_ff @(posedge clk) begin
    if (rst) begin
      pc <= RESET_ADDR;
    end else if (en) begin
      pc <= pc_next;
    end
  end

endmodule
