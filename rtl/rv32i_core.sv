// Phase 1 RV32I Single-Cycle Core (with 1-cycle stall on synchronous BRAM loads)
`timescale 1ns/1ps

module rv32i_core
  import rv32_pkg::*;
#(
  parameter logic [31:0] RESET_ADDR = 32'h0000_0000
) (
  input  logic        clk,
  input  logic        rst,

  // Instruction memory interface (synchronous 1-cycle BRAM)
  output logic        imem_en,
  output logic [31:0] imem_addr,
  input  logic [31:0] imem_rdata,

  // Data memory / MMIO interface (synchronous 1-cycle BRAM/MMIO)
  output logic        dmem_en,
  output logic [3:0]  dmem_we,
  output logic [31:0] dmem_addr,
  output logic [31:0] dmem_wdata,
  input  logic [31:0] dmem_rdata,

  // Debug / verification observability
  output logic [31:0] dbg_pc,
  output logic [31:0] dbg_instr,
  output logic        dbg_halt,
  output logic        dbg_illegal
);

  // Fetch / instruction decode fields
  logic [31:0] pc, pc_next, pc_plus4, branch_target;
  logic [31:0] instr;
  logic [6:0]  opcode;
  logic [4:0]  rd_addr, rs1_addr, rs2_addr;
  logic [2:0]  funct3;
  logic [6:0]  funct7;

  // Control signals
  imm_type_e   imm_type;
  alu_op_e     alu_op;
  wb_sel_e     wb_sel;
  logic        alu_src_a_pc, alu_src_b_imm;
  logic        rf_we_dec, rf_we_gated;
  logic        mem_read, mem_write;
  logic        is_branch, is_jal, is_jalr, is_system, illegal_instr;
  logic        cu_is_muldiv, cu_is_mac4, cu_is_csr, cu_uses_rs1, cu_uses_rs2, cu_uses_rd;
  muldiv_op_e  cu_muldiv_op;

  // Datapath signals
  logic [31:0] imm;
  logic [31:0] rs1_data, rs2_data, rs3_unused;
  logic [31:0] alu_op_a, alu_op_b, alu_result;
  logic        alu_eq, alu_lt, alu_ltu;
  logic [31:0] load_data, wb_data;

  // Control flow & stall state
  logic        branch_taken;
  logic        mem_wait_q;
  logic        halted_q;
  logic        stall;
  logic        pc_en;
  logic        is_ebreak;

  assign instr    = imem_rdata;
  assign opcode   = instr[6:0];
  assign rd_addr  = instr[11:7];
  assign funct3   = instr[14:12];
  assign rs1_addr = instr[19:15];
  assign rs2_addr = instr[24:20];
  assign funct7   = instr[31:25];

  assign is_ebreak = is_system && (instr[31:20] == 12'h001);

  // PC register
  pc_reg #(
    .RESET_ADDR (RESET_ADDR)
  ) u_pc_reg (
    .clk     (clk),
    .rst     (rst),
    .en      (pc_en),
    .pc_next (pc_next),
    .pc      (pc)
  );

  // Control unit
  control_unit u_control_unit (
    .opcode        (opcode),
    .funct3        (funct3),
    .funct7        (funct7),
    .imm_type      (imm_type),
    .alu_op        (alu_op),
    .alu_src_a_pc  (alu_src_a_pc),
    .alu_src_b_imm (alu_src_b_imm),
    .rf_we         (rf_we_dec),
    .wb_sel        (wb_sel),
    .mem_read      (mem_read),
    .mem_write     (mem_write),
    .is_branch     (is_branch),
    .is_jal        (is_jal),
    .is_jalr       (is_jalr),
    .is_muldiv     (cu_is_muldiv),
    .muldiv_op     (cu_muldiv_op),
    .is_mac4       (cu_is_mac4),
    .is_csr        (cu_is_csr),
    .uses_rs1      (cu_uses_rs1),
    .uses_rs2      (cu_uses_rs2),
    .uses_rd       (cu_uses_rd),
    .is_ebreak     (is_system),
    .illegal_instr (illegal_instr)
  );

  // Immediate generator
  imm_gen u_imm_gen (
    .instr_upper (instr[31:7]),
    .imm_type    (imm_type),
    .imm         (imm)
  );

  // Register file
  regfile #(
    .BYPASS_WB (1'b0)
  ) u_regfile (
    .clk      (clk),
    .rst      (rst),
    .we       (rf_we_gated),
    .rd_addr  (rd_addr),
    .rd_data  (wb_data),
    .rs1_addr (rs1_addr),
    .rs2_addr (rs2_addr),
    .rs3_addr (5'd0),
    .rs1_data (rs1_data),
    .rs2_data (rs2_data),
    .rs3_data (rs3_unused)
  );

  // ALU
  assign alu_op_a = alu_src_a_pc  ? pc  : rs1_data;
  assign alu_op_b = alu_src_b_imm ? imm : rs2_data;

  alu u_alu (
    .op_a   (alu_op_a),
    .op_b   (alu_op_b),
    .alu_op (alu_op),
    .result (alu_result),
    .eq     (alu_eq),
    .lt     (alu_lt),
    .ltu    (alu_ltu)
  );

  // Branch evaluation
  always_comb begin
    branch_taken = 1'b0;
    if (is_branch) begin
      case (funct3)
        F3_BEQ:  branch_taken = alu_eq;
        F3_BNE:  branch_taken = !alu_eq;
        F3_BLT:  branch_taken = alu_lt;
        F3_BGE:  branch_taken = !alu_lt;
        F3_BLTU: branch_taken = alu_ltu;
        F3_BGEU: branch_taken = !alu_ltu;
        default: branch_taken = 1'b0;
      endcase
    end
  end

  // Load stall FSM & EBREAK halt latch
  always_ff @(posedge clk) begin
    if (rst) begin
      mem_wait_q <= 1'b0;
      halted_q   <= 1'b0;
    end else begin
      if (is_ebreak) begin
        halted_q <= 1'b1;
      end
      if (mem_read && !mem_wait_q && !halted_q) begin
        mem_wait_q <= 1'b1;
      end else begin
        mem_wait_q <= 1'b0;
      end
    end
  end

  assign stall = mem_read && !mem_wait_q;
  assign pc_en = !rst && !stall && !halted_q && !is_ebreak;

  assign pc_plus4      = pc + 32'd4;
  assign branch_target = pc + imm;

  always_comb begin
    if (rst) begin
      pc_next = RESET_ADDR;
    end else if (stall || halted_q || is_ebreak) begin
      pc_next = pc;
    end else if (is_jalr) begin
      pc_next = {alu_result[31:1], 1'b0};
    end else if (is_jal || branch_taken) begin
      pc_next = branch_target;
    end else begin
      pc_next = pc_plus4;
    end
  end

  // IRAM runs on pc_next so imem_rdata stays aligned with pc after posedge clk
  assign imem_en   = 1'b1;
  assign imem_addr = pc_next;

  // Data memory / MMIO access & byte-lane alignment
  assign dmem_addr = alu_result;
  assign dmem_en   = !rst && !halted_q && (stall || mem_write);

  always_comb begin
    dmem_we    = 4'b0000;
    dmem_wdata = 32'd0;
    if (!rst && !halted_q && mem_write) begin
      case (funct3)
        F3_BYTE: begin
          dmem_we    = 4'b0001 << alu_result[1:0];
          dmem_wdata = {4{rs2_data[7:0]}};
        end
        F3_HALF: begin
          dmem_we    = alu_result[1] ? 4'b1100 : 4'b0011;
          dmem_wdata = {2{rs2_data[15:0]}};
        end
        F3_WORD: begin
          dmem_we    = 4'b1111;
          dmem_wdata = rs2_data;
        end
        default: begin
          dmem_we    = 4'b0000;
          dmem_wdata = 32'd0;
        end
      endcase
    end
  end

  // Load sub-word extraction & sign/zero extension
  logic [7:0]  load_byte;
  logic [15:0] load_half;

  always_comb begin
    case (alu_result[1:0])
      2'b00: load_byte = dmem_rdata[7:0];
      2'b01: load_byte = dmem_rdata[15:8];
      2'b10: load_byte = dmem_rdata[23:16];
      2'b11: load_byte = dmem_rdata[31:24];
    endcase
    load_half = alu_result[1] ? dmem_rdata[31:16] : dmem_rdata[15:0];

    case (funct3)
      F3_BYTE:  load_data = {{24{load_byte[7]}}, load_byte};
      F3_BYTEU: load_data = {24'd0, load_byte};
      F3_HALF:  load_data = {{16{load_half[15]}}, load_half};
      F3_HALFU: load_data = {16'd0, load_half};
      F3_WORD:  load_data = dmem_rdata;
      default:  load_data = dmem_rdata;
    endcase
  end

  // Writeback mux & gated write enable
  assign rf_we_gated = !rst && !halted_q && !stall && rf_we_dec;

  always_comb begin
    case (wb_sel)
      WB_ALU:  wb_data = alu_result;
      WB_MEM:  wb_data = load_data;
      WB_PC4:  wb_data = pc_plus4;
      default: wb_data = alu_result;
    endcase
  end

  // Observability
  assign dbg_pc      = pc;
  assign dbg_instr   = instr;
  assign dbg_halt    = halted_q;
  assign dbg_illegal = illegal_instr;

  logic _unused_rv32m;
  assign _unused_rv32m = &{1'b0, cu_is_muldiv, cu_is_mac4, cu_is_csr, cu_muldiv_op, cu_uses_rs1, cu_uses_rs2, cu_uses_rd, rs3_unused};

endmodule
