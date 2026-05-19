// RV32I Immediate Generator (I, S, B, U, J formats)
`timescale 1ns/1ps

module imm_gen
  import rv32_pkg::*;
(
  input  logic [31:7] instr_upper,
  input  imm_type_e   imm_type,
  output logic [31:0] imm
);

  always_comb begin
    case (imm_type)
      IMM_I:   imm = {{20{instr_upper[31]}}, instr_upper[31:20]};
      IMM_S:   imm = {{20{instr_upper[31]}}, instr_upper[31:25], instr_upper[11:7]};
      IMM_B:   imm = {{19{instr_upper[31]}}, instr_upper[31], instr_upper[7], instr_upper[30:25], instr_upper[11:8], 1'b0};
      IMM_U:   imm = {instr_upper[31:12], 12'b0};
      IMM_J:   imm = {{11{instr_upper[31]}}, instr_upper[31], instr_upper[19:12], instr_upper[20], instr_upper[30:21], 1'b0};
      default: imm = 32'd0;
    endcase
  end

endmodule
