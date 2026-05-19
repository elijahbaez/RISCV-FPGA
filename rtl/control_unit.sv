// RV32IM + AI-SIMD (CUSTOM-0 mac4.s8) Instruction Decoder & Control Unit
`timescale 1ns/1ps

module control_unit
  import rv32_pkg::*;
(
  input  logic [6:0] opcode,
  input  logic [2:0] funct3,
  input  logic [6:0] funct7,
  output imm_type_e  imm_type,
  output alu_op_e    alu_op,
  output logic       alu_src_a_pc,
  output logic       alu_src_b_imm,
  output logic       rf_we,
  output wb_sel_e    wb_sel,
  output logic       mem_read,
  output logic       mem_write,
  output logic       is_branch,
  output logic       is_jal,
  output logic       is_jalr,
  output logic       is_muldiv,
  output muldiv_op_e muldiv_op,
  output logic       is_mac4,
  output logic       is_csr,
  output logic       uses_rs1,
  output logic       uses_rs2,
  output logic       uses_rd,
  output logic       is_ebreak,
  output logic       illegal_instr
);

  always_comb begin
    // Safe defaults
    imm_type      = IMM_I;
    alu_op        = ALU_ADD;
    alu_src_a_pc  = 1'b0;
    alu_src_b_imm = 1'b0;
    rf_we         = 1'b0;
    wb_sel        = WB_ALU;
    mem_read      = 1'b0;
    mem_write     = 1'b0;
    is_branch     = 1'b0;
    is_jal        = 1'b0;
    is_jalr       = 1'b0;
    is_muldiv     = 1'b0;
    muldiv_op     = MULDIV_MUL;
    is_mac4       = 1'b0;
    is_csr        = 1'b0;
    uses_rs1      = 1'b0;
    uses_rs2      = 1'b0;
    uses_rd       = 1'b0;
    is_ebreak     = 1'b0;
    illegal_instr = 1'b0;

    case (opcode)
      OP_LUI: begin
        imm_type      = IMM_U;
        alu_op        = ALU_COPY_B;
        alu_src_b_imm = 1'b1;
        rf_we         = 1'b1;
        wb_sel        = WB_ALU;
      end

      OP_AUIPC: begin
        imm_type      = IMM_U;
        alu_op        = ALU_ADD;
        alu_src_a_pc  = 1'b1;
        alu_src_b_imm = 1'b1;
        rf_we         = 1'b1;
        wb_sel        = WB_ALU;
      end

      OP_JAL: begin
        imm_type = IMM_J;
        rf_we    = 1'b1;
        wb_sel   = WB_PC4;
        is_jal   = 1'b1;
      end

      OP_JALR: begin
        if (funct3 == 3'b000) begin
          imm_type      = IMM_I;
          alu_op        = ALU_ADD;
          alu_src_b_imm = 1'b1;
          rf_we         = 1'b1;
          wb_sel        = WB_PC4;
          is_jalr       = 1'b1;
          uses_rs1      = 1'b1;
        end else begin
          illegal_instr = 1'b1;
        end
      end

      OP_BRANCH: begin
        imm_type = IMM_B;
        uses_rs1 = 1'b1;
        uses_rs2 = 1'b1;
        case (funct3)
          F3_BEQ, F3_BNE, F3_BLT, F3_BGE, F3_BLTU, F3_BGEU: is_branch = 1'b1;
          default: illegal_instr = 1'b1;
        endcase
      end

      OP_LOAD: begin
        imm_type      = IMM_I;
        alu_op        = ALU_ADD;
        alu_src_b_imm = 1'b1;
        wb_sel        = WB_MEM;
        uses_rs1      = 1'b1;
        case (funct3)
          F3_BYTE, F3_HALF, F3_WORD, F3_BYTEU, F3_HALFU: begin
            rf_we    = 1'b1;
            mem_read = 1'b1;
          end
          default: illegal_instr = 1'b1;
        endcase
      end

      OP_STORE: begin
        imm_type      = IMM_S;
        alu_op        = ALU_ADD;
        alu_src_b_imm = 1'b1;
        uses_rs1      = 1'b1;
        uses_rs2      = 1'b1;
        case (funct3)
          F3_BYTE, F3_HALF, F3_WORD: mem_write = 1'b1;
          default: illegal_instr = 1'b1;
        endcase
      end

      OP_IMM: begin
        imm_type      = IMM_I;
        alu_src_b_imm = 1'b1;
        wb_sel        = WB_ALU;
        uses_rs1      = 1'b1;
        case (funct3)
          3'b000: begin alu_op = ALU_ADD;  rf_we = 1'b1; end // ADDI
          3'b010: begin alu_op = ALU_SLT;  rf_we = 1'b1; end // SLTI
          3'b011: begin alu_op = ALU_SLTU; rf_we = 1'b1; end // SLTIU
          3'b100: begin alu_op = ALU_XOR;  rf_we = 1'b1; end // XORI
          3'b110: begin alu_op = ALU_OR;   rf_we = 1'b1; end // ORI
          3'b111: begin alu_op = ALU_AND;  rf_we = 1'b1; end // ANDI
          3'b001: begin
            if (funct7 == 7'b000_0000) begin
              alu_op = ALU_SLL;
              rf_we  = 1'b1;
            end else begin
              illegal_instr = 1'b1;
            end
          end
          3'b101: begin
            if (funct7 == 7'b000_0000) begin
              alu_op = ALU_SRL;
              rf_we  = 1'b1;
            end else if (funct7 == 7'b010_0000) begin
              alu_op = ALU_SRA;
              rf_we  = 1'b1;
            end else begin
              illegal_instr = 1'b1;
            end
          end
          default: illegal_instr = 1'b1;
        endcase
      end

      OP_REG: begin
        wb_sel   = WB_ALU;
        uses_rs1 = 1'b1;
        uses_rs2 = 1'b1;
        if (funct7 == 7'b000_0001) begin
          // RV32M extension
          is_muldiv = 1'b1;
          muldiv_op = muldiv_op_e'(funct3);
          rf_we     = 1'b1;
        end else begin
          case (funct3)
            3'b000: begin
              if (funct7 == 7'b000_0000)      begin alu_op = ALU_ADD;  rf_we = 1'b1; end
              else if (funct7 == 7'b010_0000) begin alu_op = ALU_SUB;  rf_we = 1'b1; end
              else                            illegal_instr = 1'b1;
            end
            3'b001: begin
              if (funct7 == 7'b000_0000)      begin alu_op = ALU_SLL;  rf_we = 1'b1; end
              else                            illegal_instr = 1'b1;
            end
            3'b010: begin
              if (funct7 == 7'b000_0000)      begin alu_op = ALU_SLT;  rf_we = 1'b1; end
              else                            illegal_instr = 1'b1;
            end
            3'b011: begin
              if (funct7 == 7'b000_0000)      begin alu_op = ALU_SLTU; rf_we = 1'b1; end
              else                            illegal_instr = 1'b1;
            end
            3'b100: begin
              if (funct7 == 7'b000_0000)      begin alu_op = ALU_XOR;  rf_we = 1'b1; end
              else                            illegal_instr = 1'b1;
            end
            3'b101: begin
              if (funct7 == 7'b000_0000)      begin alu_op = ALU_SRL;  rf_we = 1'b1; end
              else if (funct7 == 7'b010_0000) begin alu_op = ALU_SRA;  rf_we = 1'b1; end
              else                            illegal_instr = 1'b1;
            end
            3'b110: begin
              if (funct7 == 7'b000_0000)      begin alu_op = ALU_OR;   rf_we = 1'b1; end
              else                            illegal_instr = 1'b1;
            end
            3'b111: begin
              if (funct7 == 7'b000_0000)      begin alu_op = ALU_AND;  rf_we = 1'b1; end
              else                            illegal_instr = 1'b1;
            end
            default: illegal_instr = 1'b1;
          endcase
        end
      end

      OP_CUSTOM0: begin
        // Custom AI-SIMD mac4.s8 rd, rs1, rs2 (funct3=0, funct7=0)
        if (funct3 == 3'b000 && funct7 == 7'b000_0000) begin
          is_mac4  = 1'b1;
          rf_we    = 1'b1;
          wb_sel   = WB_ALU;
          uses_rs1 = 1'b1;
          uses_rs2 = 1'b1;
          uses_rd  = 1'b1;
        end else begin
          illegal_instr = 1'b1;
        end
      end

      OP_MISC_MEM: begin
        // FENCE / FENCE.I treated as NOP
        if (funct3 != 3'b000 && funct3 != 3'b001) begin
          illegal_instr = 1'b1;
        end
      end

      OP_SYSTEM: begin
        if (funct3 == 3'b000) begin
          is_ebreak = 1'b1;
        end else if (funct3 != 3'b100) begin
          // Zicsr instructions (mcycle/minstret)
          imm_type = IMM_I;
          is_csr   = 1'b1;
          rf_we    = 1'b1;
          wb_sel   = WB_CSR;
          uses_rs1 = !funct3[2];
        end else begin
          illegal_instr = 1'b1;
        end
      end

      default: begin
        illegal_instr = 1'b1;
      end
    endcase
  end

endmodule
