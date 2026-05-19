// Phase 3 5-Stage Pipelined RV32IM + AI-SIMD (mac4.s8) Core with 64-bit CSRs
`timescale 1ns/1ps

module rv32im_pipe_core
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

  // Retirement & debug observability
  output logic        wb_valid,
  output logic [31:0] wb_pc,
  output logic        wb_rf_we,
  output logic [4:0]  wb_rd_addr,
  output logic [31:0] wb_rd_data,
  output logic        dbg_halt,
  output logic        dbg_illegal
);

  // =========================================================================
  // Pipeline Register Structs
  // =========================================================================
  typedef struct packed {
    logic        valid;
    logic [31:0] pc;
    logic [31:0] pc_plus4;
  } if_id_t;

  typedef struct packed {
    logic        valid;
    logic [31:0] pc;
    logic [31:0] pc_plus4;
    logic [31:0] rs1_data;
    logic [31:0] rs2_data;
    logic [31:0] rs3_data;
    logic [31:0] imm;
    logic [4:0]  rs1_zimm;
    logic [4:0]  rd_addr;
    logic [2:0]  funct3;
    alu_op_e     alu_op;
    logic        alu_src_a_pc;
    logic        alu_src_b_imm;
    logic        rf_we;
    wb_sel_e     wb_sel;
    logic        mem_read;
    logic        mem_write;
    logic        is_branch;
    logic        is_jal;
    logic        is_jalr;
    logic        is_muldiv;
    muldiv_op_e  muldiv_op;
    logic        is_mac4;
    logic        is_csr;
    logic        is_ebreak;
    logic        illegal_instr;
    fwd_sel_e    fwd_a;
    fwd_sel_e    fwd_b;
    fwd_sel_e    fwd_c;
  } id_ex_t;

  typedef struct packed {
    logic        valid;
    logic [31:0] pc;
    logic [31:0] alu_result;
    logic [4:0]  rd_addr;
    logic [2:0]  funct3;
    logic        rf_we;
    wb_sel_e     wb_sel;
    logic        mem_read;
    logic        is_ebreak;
    logic        illegal_instr;
  } ex_mem_t;

  typedef struct packed {
    logic        valid;
    logic [31:0] pc;
    logic [31:0] wb_data;
    logic [4:0]  rd_addr;
    logic        rf_we;
    logic        is_ebreak;
    logic        illegal_instr;
  } mem_wb_t;

  if_id_t  if_id_q;
  id_ex_t  id_ex_q;
  ex_mem_t ex_mem_q;
  mem_wb_t mem_wb_q;

  // Hazard & control signals
  fwd_sel_e id_fwd_a, id_fwd_b, id_fwd_c;
  logic     pc_en, if_id_en, id_ex_en, ex_mem_en;
  logic     flush_if_id, flush_id_ex, flush_ex_mem;
  logic     ex_redirect, ex_stall;
  logic     halted_fe_q, dbg_halt_q;

  // =========================================================================
  // Stage 1: IF (Instruction Fetch)
  // =========================================================================
  logic [31:0] pc_if, pc_if_next, ex_target;
  logic        pc_en_gated;

  assign pc_if_next  = ex_redirect ? ex_target : (pc_if + 32'd4);
  assign pc_en_gated = !rst && !halted_fe_q && !(id_ex_q.valid && id_ex_q.is_ebreak) && pc_en;

  pc_reg #(
    .RESET_ADDR (RESET_ADDR)
  ) u_pc_reg (
    .clk     (clk),
    .rst     (rst),
    .en      (pc_en_gated),
    .pc_next (pc_if_next),
    .pc      (pc_if)
  );

  assign imem_en   = !rst && !halted_fe_q && (pc_en || flush_if_id);
  assign imem_addr = pc_if;

  always_ff @(posedge clk) begin
    if (rst) begin
      if_id_q.valid    <= 1'b0;
      if_id_q.pc       <= 32'd0;
      if_id_q.pc_plus4 <= 32'd0;
    end else if (flush_if_id || halted_fe_q || (id_ex_q.valid && id_ex_q.is_ebreak)) begin
      if_id_q.valid <= 1'b0;
    end else if (if_id_en) begin
      if_id_q.valid    <= 1'b1;
      if_id_q.pc       <= pc_if;
      if_id_q.pc_plus4 <= pc_if + 32'd4;
    end
  end

  // =========================================================================
  // Stage 2: ID (Instruction Decode & 3-Port Register File Read)
  // =========================================================================
  logic [31:0] id_instr;
  logic [6:0]  id_opcode, id_funct7;
  logic [4:0]  id_rd_addr, id_rs1_addr, id_rs2_addr;
  logic [2:0]  id_funct3;

  imm_type_e   id_imm_type;
  alu_op_e     id_alu_op;
  wb_sel_e     id_wb_sel;
  muldiv_op_e  id_muldiv_op;
  logic        id_alu_src_a_pc, id_alu_src_b_imm;
  logic        id_rf_we, id_mem_read, id_mem_write;
  logic        id_is_branch, id_is_jal, id_is_jalr, id_is_muldiv, id_is_mac4, id_is_csr;
  logic        id_uses_rs1, id_uses_rs2, id_uses_rd, id_is_system, id_is_ebreak, id_illegal;
  logic [31:0] id_imm, id_rs1_data, id_rs2_data, id_rs3_data;

  assign id_instr    = imem_rdata;
  assign id_opcode   = id_instr[6:0];
  assign id_rd_addr  = id_instr[11:7];
  assign id_funct3   = id_instr[14:12];
  assign id_rs1_addr = id_instr[19:15];
  assign id_rs2_addr = id_instr[24:20];
  assign id_funct7   = id_instr[31:25];

  control_unit u_control_unit (
    .opcode        (id_opcode),
    .funct3        (id_funct3),
    .funct7        (id_funct7),
    .imm_type      (id_imm_type),
    .alu_op        (id_alu_op),
    .alu_src_a_pc  (id_alu_src_a_pc),
    .alu_src_b_imm (id_alu_src_b_imm),
    .rf_we         (id_rf_we),
    .wb_sel        (id_wb_sel),
    .mem_read      (id_mem_read),
    .mem_write     (id_mem_write),
    .is_branch     (id_is_branch),
    .is_jal        (id_is_jal),
    .is_jalr       (id_is_jalr),
    .is_muldiv     (id_is_muldiv),
    .muldiv_op     (id_muldiv_op),
    .is_mac4       (id_is_mac4),
    .is_csr        (id_is_csr),
    .uses_rs1      (id_uses_rs1),
    .uses_rs2      (id_uses_rs2),
    .uses_rd       (id_uses_rd),
    .is_ebreak     (id_is_system),
    .illegal_instr (id_illegal)
  );

  assign id_is_ebreak = id_is_system && (id_instr[31:20] == 12'h001);

  imm_gen u_imm_gen (
    .instr_upper (id_instr[31:7]),
    .imm_type    (id_imm_type),
    .imm         (id_imm)
  );

  regfile #(
    .BYPASS_WB (1'b1)
  ) u_regfile (
    .clk      (clk),
    .rst      (rst),
    .we       (mem_wb_q.valid && mem_wb_q.rf_we),
    .rd_addr  (mem_wb_q.rd_addr),
    .rd_data  (mem_wb_q.wb_data),
    .rs1_addr (id_rs1_addr),
    .rs2_addr (id_rs2_addr),
    .rs3_addr (id_rd_addr),
    .rs1_data (id_rs1_data),
    .rs2_data (id_rs2_data),
    .rs3_data (id_rs3_data)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      id_ex_q <= '0;
    end else if (id_ex_en) begin
      if (flush_id_ex || halted_fe_q || (id_ex_q.valid && id_ex_q.is_ebreak)) begin
        // Reset only control/valid bits on flush to avoid high SR fanout on data FFs
        id_ex_q.valid         <= 1'b0;
        id_ex_q.rf_we         <= 1'b0;
        id_ex_q.mem_read      <= 1'b0;
        id_ex_q.mem_write     <= 1'b0;
        id_ex_q.is_branch     <= 1'b0;
        id_ex_q.is_jal        <= 1'b0;
        id_ex_q.is_jalr       <= 1'b0;
        id_ex_q.is_muldiv     <= 1'b0;
        id_ex_q.is_mac4       <= 1'b0;
        id_ex_q.is_csr        <= 1'b0;
        id_ex_q.is_ebreak     <= 1'b0;
        id_ex_q.illegal_instr <= 1'b0;
      end else begin
        id_ex_q.valid         <= if_id_q.valid;
        id_ex_q.pc            <= if_id_q.pc;
        id_ex_q.pc_plus4      <= if_id_q.pc_plus4;
        id_ex_q.rs1_data      <= id_rs1_data;
        id_ex_q.rs2_data      <= id_rs2_data;
        id_ex_q.rs3_data      <= id_rs3_data;
        id_ex_q.imm           <= id_imm;
        id_ex_q.rs1_zimm      <= id_rs1_addr;
        id_ex_q.rd_addr       <= id_rd_addr;
        id_ex_q.funct3        <= id_funct3;
        id_ex_q.alu_op        <= id_alu_op;
        id_ex_q.alu_src_a_pc  <= id_alu_src_a_pc;
        id_ex_q.alu_src_b_imm <= id_alu_src_b_imm;
        id_ex_q.rf_we         <= if_id_q.valid ? id_rf_we     : 1'b0;
        id_ex_q.wb_sel        <= id_wb_sel;
        id_ex_q.mem_read      <= if_id_q.valid ? id_mem_read  : 1'b0;
        id_ex_q.mem_write     <= if_id_q.valid ? id_mem_write : 1'b0;
        id_ex_q.is_branch     <= if_id_q.valid ? id_is_branch : 1'b0;
        id_ex_q.is_jal        <= if_id_q.valid ? id_is_jal    : 1'b0;
        id_ex_q.is_jalr       <= if_id_q.valid ? id_is_jalr   : 1'b0;
        id_ex_q.is_muldiv     <= if_id_q.valid ? id_is_muldiv : 1'b0;
        id_ex_q.muldiv_op     <= id_muldiv_op;
        id_ex_q.is_mac4       <= if_id_q.valid ? id_is_mac4   : 1'b0;
        id_ex_q.is_csr        <= if_id_q.valid ? id_is_csr    : 1'b0;
        id_ex_q.is_ebreak     <= if_id_q.valid ? id_is_ebreak : 1'b0;
        id_ex_q.illegal_instr <= if_id_q.valid ? id_illegal   : 1'b0;
        id_ex_q.fwd_a         <= id_fwd_a;
        id_ex_q.fwd_b         <= id_fwd_b;
        id_ex_q.fwd_c         <= id_fwd_c;
      end
    end
  end

  // =========================================================================
  // Stage 3: EX (Forwarding, ALU, Branch/Jump, RV32M, mac4.s8, CSRs)
  // =========================================================================
  logic [31:0] ex_rs1_fwd, ex_rs2_fwd, ex_rs3_fwd;
  logic [31:0] ex_alu_op_a, ex_alu_op_b, ex_alu_result, ex_mem_eff_addr;
  logic        ex_alu_eq, ex_alu_lt, ex_alu_ltu;
  logic        ex_branch_taken;

  logic        mul_start, mul_done, mul_stall;
  logic [31:0] mul_result;
  logic        mac4_start, mac4_done, mac4_stall;
  logic [31:0] mac4_result;
  logic [31:0] csr_rdata, csr_wdata;
  logic        csr_we_req;
  logic [31:0] ex_result_sel;

  always_comb begin
    case (id_ex_q.fwd_a)
      FWD_EX_MEM: ex_rs1_fwd = ex_mem_q.alu_result;
      FWD_MEM_WB: ex_rs1_fwd = mem_wb_q.wb_data;
      default:    ex_rs1_fwd = id_ex_q.rs1_data;
    endcase

    case (id_ex_q.fwd_b)
      FWD_EX_MEM: ex_rs2_fwd = ex_mem_q.alu_result;
      FWD_MEM_WB: ex_rs2_fwd = mem_wb_q.wb_data;
      default:    ex_rs2_fwd = id_ex_q.rs2_data;
    endcase

    case (id_ex_q.fwd_c)
      FWD_EX_MEM: ex_rs3_fwd = ex_mem_q.alu_result;
      FWD_MEM_WB: ex_rs3_fwd = mem_wb_q.wb_data;
      default:    ex_rs3_fwd = id_ex_q.rs3_data;
    endcase
  end

  assign ex_alu_op_a = id_ex_q.alu_src_a_pc  ? id_ex_q.pc  : ex_rs1_fwd;
  assign ex_alu_op_b = id_ex_q.alu_src_b_imm ? id_ex_q.imm : ex_rs2_fwd;

  alu u_alu (
    .op_a   (ex_alu_op_a),
    .op_b   (ex_alu_op_b),
    .alu_op (id_ex_q.alu_op),
    .result (ex_alu_result),
    .eq     (ex_alu_eq),
    .lt     (ex_alu_lt),
    .ltu    (ex_alu_ltu)
  );

  // Pipelined 4-way packed INT8 SIMD MAC (mac4.s8, 1 DSP MREG stage)
  assign mac4_start = id_ex_q.valid && id_ex_q.is_mac4 && !mac4_done;

  mac4_unit u_mac4_unit (
    .clk    (clk),
    .rst    (rst),
    .start  (mac4_start),
    .op_a   (ex_rs1_fwd),
    .op_b   (ex_rs2_fwd),
    .acc_in (ex_rs3_fwd),
    .stall  (mac4_stall),
    .done   (mac4_done),
    .result (mac4_result)
  );

  // RV32M Multiplier / Divider
  assign mul_start = id_ex_q.valid && id_ex_q.is_muldiv && !mul_done;

  mul_unit u_mul_unit (
    .clk    (clk),
    .rst    (rst),
    .start  (mul_start),
    .op     (id_ex_q.muldiv_op),
    .op_a   (ex_rs1_fwd),
    .op_b   (ex_rs2_fwd),
    .stall  (mul_stall),
    .done   (mul_done),
    .result (mul_result)
  );

  assign ex_stall = (id_ex_q.valid && id_ex_q.is_muldiv && mul_stall) ||
                    (id_ex_q.valid && id_ex_q.is_mac4   && mac4_stall);

  // 64-bit Hardware Performance Counters (mcycle, minstret)
  assign csr_wdata  = id_ex_q.funct3[2] ? {27'd0, id_ex_q.rs1_zimm} : ex_rs1_fwd;
  assign csr_we_req = (id_ex_q.funct3[1:0] == 2'b01) || (id_ex_q.rs1_zimm != 5'd0);

  csr_unit u_csr_unit (
    .clk         (clk),
    .rst         (rst),
    .halt        (dbg_halt_q),
    .instret_inc (mem_wb_q.valid && !dbg_halt_q),
    .csr_en      (id_ex_q.valid && id_ex_q.is_csr),
    .csr_op      (id_ex_q.funct3[1:0]),
    .csr_addr    (id_ex_q.imm[11:0]),
    .csr_wdata   (csr_wdata),
    .csr_we_req  (csr_we_req),
    .csr_rdata   (csr_rdata)
  );

  // Branch & Jump resolution
  always_comb begin
    ex_branch_taken = 1'b0;
    if (id_ex_q.valid && id_ex_q.is_branch) begin
      case (id_ex_q.funct3)
        F3_BEQ:  ex_branch_taken = ex_alu_eq;
        F3_BNE:  ex_branch_taken = !ex_alu_eq;
        F3_BLT:  ex_branch_taken = ex_alu_lt;
        F3_BGE:  ex_branch_taken = !ex_alu_lt;
        F3_BLTU: ex_branch_taken = ex_alu_ltu;
        F3_BGEU: ex_branch_taken = !ex_alu_ltu;
        default: ex_branch_taken = 1'b0;
      endcase
    end
  end

  assign ex_redirect     = id_ex_q.valid && (id_ex_q.is_jal || id_ex_q.is_jalr || ex_branch_taken);
  assign ex_mem_eff_addr = ex_rs1_fwd + id_ex_q.imm;
  assign ex_target       = id_ex_q.is_jalr ? {ex_mem_eff_addr[31:1], 1'b0} : (id_ex_q.pc + id_ex_q.imm);

  always_comb begin
    if (id_ex_q.wb_sel == WB_PC4) begin
      ex_result_sel = id_ex_q.pc_plus4;
    end else if (id_ex_q.wb_sel == WB_CSR) begin
      ex_result_sel = csr_rdata;
    end else if (id_ex_q.is_muldiv) begin
      ex_result_sel = mul_result;
    end else if (id_ex_q.is_mac4) begin
      ex_result_sel = mac4_result;
    end else begin
      ex_result_sel = ex_alu_result;
    end
  end

  // Data memory / MMIO signals driven at EX->MEM boundary into synchronous BRAM
  assign dmem_addr = ex_mem_eff_addr;
  assign dmem_en   = !rst && id_ex_q.valid && (id_ex_q.mem_read || id_ex_q.mem_write);

  always_comb begin
    dmem_we    = 4'b0000;
    dmem_wdata = 32'd0;
    if (!rst && id_ex_q.valid && id_ex_q.mem_write) begin
      case (id_ex_q.funct3)
        F3_BYTE: begin
          dmem_we    = 4'b0001 << ex_mem_eff_addr[1:0];
          dmem_wdata = {4{ex_rs2_fwd[7:0]}};
        end
        F3_HALF: begin
          dmem_we    = ex_mem_eff_addr[1] ? 4'b1100 : 4'b0011;
          dmem_wdata = {2{ex_rs2_fwd[15:0]}};
        end
        F3_WORD: begin
          dmem_we    = 4'b1111;
          dmem_wdata = ex_rs2_fwd;
        end
        default: begin
          dmem_we    = 4'b0000;
          dmem_wdata = 32'd0;
        end
      endcase
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      ex_mem_q <= '0;
    end else if (ex_mem_en) begin
      if (flush_ex_mem) begin
        ex_mem_q.valid         <= 1'b0;
        ex_mem_q.rf_we         <= 1'b0;
        ex_mem_q.mem_read      <= 1'b0;
        ex_mem_q.is_ebreak     <= 1'b0;
        ex_mem_q.illegal_instr <= 1'b0;
      end else begin
        ex_mem_q.valid         <= id_ex_q.valid;
        ex_mem_q.pc            <= id_ex_q.pc;
        ex_mem_q.alu_result    <= ex_result_sel;
        ex_mem_q.rd_addr       <= id_ex_q.rd_addr;
        ex_mem_q.funct3        <= id_ex_q.funct3;
        ex_mem_q.rf_we         <= id_ex_q.valid ? id_ex_q.rf_we         : 1'b0;
        ex_mem_q.wb_sel        <= id_ex_q.wb_sel;
        ex_mem_q.mem_read      <= id_ex_q.valid ? id_ex_q.mem_read      : 1'b0;
        ex_mem_q.is_ebreak     <= id_ex_q.valid ? id_ex_q.is_ebreak     : 1'b0;
        ex_mem_q.illegal_instr <= id_ex_q.valid ? id_ex_q.illegal_instr : 1'b0;
      end
    end
  end

  // =========================================================================
  // Stage 4: MEM (Synchronous BRAM Read Extraction)
  // =========================================================================
  logic [7:0]  mem_load_byte;
  logic [15:0] mem_load_half;
  logic [31:0] mem_load_data, mem_wb_data_mux;

  always_comb begin
    case (ex_mem_q.alu_result[1:0])
      2'b00: mem_load_byte = dmem_rdata[7:0];
      2'b01: mem_load_byte = dmem_rdata[15:8];
      2'b10: mem_load_byte = dmem_rdata[23:16];
      2'b11: mem_load_byte = dmem_rdata[31:24];
    endcase
    mem_load_half = ex_mem_q.alu_result[1] ? dmem_rdata[31:16] : dmem_rdata[15:0];

    case (ex_mem_q.funct3)
      F3_BYTE:  mem_load_data = {{24{mem_load_byte[7]}}, mem_load_byte};
      F3_BYTEU: mem_load_data = {24'd0, mem_load_byte};
      F3_HALF:  mem_load_data = {{16{mem_load_half[15]}}, mem_load_half};
      F3_HALFU: mem_load_data = {16'd0, mem_load_half};
      F3_WORD:  mem_load_data = dmem_rdata;
      default:  mem_load_data = dmem_rdata;
    endcase

    mem_wb_data_mux = (ex_mem_q.wb_sel == WB_MEM && ex_mem_q.mem_read)
                      ? mem_load_data
                      : ex_mem_q.alu_result;
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      mem_wb_q <= '0;
    end else begin
      mem_wb_q.valid         <= ex_mem_q.valid;
      mem_wb_q.pc            <= ex_mem_q.pc;
      mem_wb_q.wb_data       <= mem_wb_data_mux;
      mem_wb_q.rd_addr       <= ex_mem_q.rd_addr;
      mem_wb_q.rf_we         <= ex_mem_q.valid ? ex_mem_q.rf_we         : 1'b0;
      mem_wb_q.is_ebreak     <= ex_mem_q.valid ? ex_mem_q.is_ebreak     : 1'b0;
      mem_wb_q.illegal_instr <= ex_mem_q.valid ? ex_mem_q.illegal_instr : 1'b0;
    end
  end

  // =========================================================================
  // Stage 5: WB & EBREAK Halt Drain
  // =========================================================================
  always_ff @(posedge clk) begin
    if (rst) begin
      halted_fe_q <= 1'b0;
      dbg_halt_q  <= 1'b0;
    end else begin
      if (id_ex_q.valid && id_ex_q.is_ebreak) begin
        halted_fe_q <= 1'b1;
      end
      if (mem_wb_q.valid && mem_wb_q.is_ebreak) begin
        dbg_halt_q <= 1'b1;
      end
    end
  end

  assign wb_valid    = mem_wb_q.valid;
  assign wb_pc       = mem_wb_q.pc;
  assign wb_rf_we    = mem_wb_q.valid && mem_wb_q.rf_we;
  assign wb_rd_addr  = mem_wb_q.rd_addr;
  assign wb_rd_data  = mem_wb_q.wb_data;
  assign dbg_halt    = dbg_halt_q;
  assign dbg_illegal = mem_wb_q.valid && mem_wb_q.illegal_instr;

  // =========================================================================
  // Hazard Unit
  // =========================================================================
  hazard_unit u_hazard_unit (
    .id_valid     (if_id_q.valid),
    .id_rs1_addr  (id_rs1_addr),
    .id_rs2_addr  (id_rs2_addr),
    .id_rd_addr   (id_rd_addr),
    .id_uses_rs1  (id_uses_rs1),
    .id_uses_rs2  (id_uses_rs2),
    .id_uses_rd   (id_uses_rd),
    .ex_valid     (id_ex_q.valid),
    .ex_rf_we     (id_ex_q.rf_we),
    .ex_rd_addr   (id_ex_q.rd_addr),
    .ex_mem_read  (id_ex_q.mem_read),
    .ex_redirect  (ex_redirect),
    .ex_stall     (ex_stall),
    .mem_valid    (ex_mem_q.valid),
    .mem_rf_we    (ex_mem_q.rf_we),
    .mem_rd_addr  (ex_mem_q.rd_addr),
    .id_fwd_a     (id_fwd_a),
    .id_fwd_b     (id_fwd_b),
    .id_fwd_c     (id_fwd_c),
    .pc_en        (pc_en),
    .if_id_en     (if_id_en),
    .id_ex_en     (id_ex_en),
    .ex_mem_en    (ex_mem_en),
    .flush_if_id  (flush_if_id),
    .flush_id_ex  (flush_id_ex),
    .flush_ex_mem (flush_ex_mem)
  );

  logic _unused_imm_upper;
  assign _unused_imm_upper = &{1'b0, id_ex_q.imm[31:12]};

endmodule
