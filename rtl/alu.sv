// RV32I Arithmetic Logic Unit with comparison flags
`timescale 1ns/1ps

module alu
  import rv32_pkg::*;
(
  input  logic [31:0] op_a,
  input  logic [31:0] op_b,
  input  alu_op_e     alu_op,
  output logic [31:0] result,
  output logic        eq,
  output logic        lt,
  output logic        ltu
);

  assign eq  = (op_a == op_b);
  assign lt  = ($signed(op_a) < $signed(op_b));
  assign ltu = (op_a < op_b);

  always_comb begin
    case (alu_op)
      ALU_ADD:    result = op_a + op_b;
      ALU_SUB:    result = op_a - op_b;
      ALU_SLL:    result = op_a << op_b[4:0];
      ALU_SLT:    result = {31'd0, lt};
      ALU_SLTU:   result = {31'd0, ltu};
      ALU_XOR:    result = op_a ^ op_b;
      ALU_SRL:    result = op_a >> op_b[4:0];
      ALU_SRA:    result = $unsigned($signed(op_a) >>> op_b[4:0]);
      ALU_OR:     result = op_a | op_b;
      ALU_AND:    result = op_a & op_b;
      ALU_COPY_B: result = op_b;
      default:    result = 32'd0;
    endcase
  end

endmodule
