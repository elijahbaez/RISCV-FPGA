// Constrained-Random Instruction & SPI Sequence Items for Phase 5 UVM

typedef enum int {
  CAT_OP_IMM = 0,
  CAT_OP_REG = 1,
  CAT_MULDIV = 2,
  CAT_MAC4   = 3,
  CAT_LOAD   = 4,
  CAT_STORE  = 5,
  CAT_BRANCH = 6,
  CAT_JAL    = 7,
  CAT_JALR   = 8,
  CAT_LUI    = 9,
  CAT_AUIPC  = 10,
  CAT_CSR    = 11
} rv32_instr_cat_e;

class rv32_instr_item extends uvm_sequence_item;
  `uvm_object_utils(rv32_instr_item)

  rand rv32_instr_cat_e cat;
  rand logic [4:0]  rd;
  rand logic [4:0]  rs1;
  rand logic [4:0]  rs2;
  rand logic [2:0]  funct3;
  rand logic        sub_sra;     // 0=ADD/SRL, 1=SUB/SRA
  rand logic [11:0] imm12;
  rand logic [19:0] imm20;
  rand logic [2:0]  fwd_offset;  // Forward branch/jump distance in instructions (2..5)
  rand bit          use_boundary_rs;

  function new(string name = "rv32_instr_item");
    super.new(name);
  endfunction

  // Weighted constrained-random instruction mix favoring RAW/load-use/mac4/MULDIV hazards
  constraint c_cat_dist {
    cat dist {
      CAT_OP_IMM := 16,
      CAT_OP_REG := 16,
      CAT_MULDIV := 14,
      CAT_MAC4   := 18,
      CAT_LOAD   := 12,
      CAT_STORE  := 8,
      CAT_BRANCH := 6,
      CAT_JAL    := 3,
      CAT_JALR   := 2,
      CAT_LUI    := 2,
      CAT_AUIPC  := 1,
      CAT_CSR    := 2
    };
  }

  // Reserve x7 as fixed DRAM base (0x1000_0000), x8..x11 as 0x7F/0x80 edge values,
  // x12 as link register, x13 as JALR helper base; active pool x0..x6 drives dense RAW forwarding.
  constraint c_regs {
    if (cat == CAT_STORE || cat == CAT_BRANCH) {
      rd == 5'd0;
    } else if (cat == CAT_JAL || cat == CAT_JALR) {
      rd inside {5'd0, 5'd12};
    } else {
      rd dist { [5'd1:5'd6] := 94, 5'd0 := 6 };
    }

    if (cat == CAT_LOAD || cat == CAT_STORE) {
      rs1 == 5'd7; // Dedicated DRAM base pointer (0x1000_0000)
    } else if (cat == CAT_JALR) {
      rs1 == 5'd13; // Dedicated AUIPC-seeded JALR target register
    } else if (use_boundary_rs) {
      rs1 inside {[5'd8:5'd11]};
    } else {
      rs1 dist { [5'd1:5'd6] := 92, 5'd0 := 8 };
    }

    if (use_boundary_rs) {
      rs2 inside {[5'd8:5'd11]};
    } else {
      rs2 dist { [5'd1:5'd6] := 92, 5'd0 := 8 };
    }

    use_boundary_rs dist { 1'b1 := 25, 1'b0 := 75 };
  }

  constraint c_funct3 {
    if (cat == CAT_OP_IMM) {
      funct3 inside {3'd0, 3'd1, 3'd2, 3'd3, 3'd4, 3'd5, 3'd6, 3'd7};
    } else if (cat == CAT_OP_REG) {
      funct3 inside {3'd0, 3'd1, 3'd2, 3'd3, 3'd4, 3'd5, 3'd6, 3'd7};
    } else if (cat == CAT_MULDIV) {
      funct3 inside {3'd0, 3'd1, 3'd2, 3'd3, 3'd4, 3'd5, 3'd6, 3'd7};
    } else if (cat == CAT_LOAD) {
      funct3 inside {3'd0, 3'd1, 3'd2, 3'd4, 3'd5}; // LB, LH, LW, LBU, LHU
    } else if (cat == CAT_STORE) {
      funct3 inside {3'd0, 3'd1, 3'd2};             // SB, SH, SW
    } else if (cat == CAT_BRANCH) {
      funct3 inside {3'd0, 3'd1, 3'd4, 3'd5, 3'd6, 3'd7};
    } else {
      funct3 == 3'd0;
    }

    if ((cat == CAT_OP_IMM) && (funct3 == 3'd1)) {
      sub_sra == 1'b0;
    } else if ((cat == CAT_OP_REG) && !(funct3 inside {3'd0, 3'd5})) {
      sub_sra == 1'b0;
    }
  }

  constraint c_imms {
    if (cat == CAT_LOAD || cat == CAT_STORE) {
      imm12 inside {[12'd0:12'd252]};
      if (funct3 == 3'd2)      imm12[1:0] == 2'b00; // Word aligned
      else if (funct3 inside {3'd1, 3'd5}) imm12[0] == 1'b0; // Half aligned
    } else if ((cat == CAT_OP_IMM) && (funct3 inside {3'd1, 3'd5})) {
      imm12[11:5] == 7'd0;
      imm12[4:0] inside {5'd0, 5'd1, 5'd4, 5'd7, 5'd15, 5'd31};
    } else if (cat == CAT_OP_IMM) {
      imm12 dist { 12'h07F := 10, 12'hF80 := 10, 12'hFFF := 10, 12'h000 := 10, [12'd1:12'd63] := 60 };
    } else {
      imm12 == 12'd0;
    }

    fwd_offset inside {[3'd2:3'd5]};
    imm20 dist { 20'h7F807 := 15, 20'h80000 := 15, 20'h00001 := 15, [20'h00002:20'h00100] := 55 };
  }

  function logic [31:0] encode(input int csr_idx = 0);
    logic [31:0] ins;
    logic [12:0] br_imm;
    logic [20:0] jal_imm;
    logic [11:0] eff_imm12;
    ins = INSTR_NOP;
    case (cat)
      CAT_OP_IMM: begin
        eff_imm12 = imm12;
        if (funct3 == 3'd5 && sub_sra) eff_imm12[11:5] = 7'b0100000;
        ins = {eff_imm12, rs1, funct3, rd, 7'b0010011};
      end
      CAT_OP_REG: begin
        ins = {sub_sra ? 7'b0100000 : 7'b0000000, rs2, rs1, funct3, rd, 7'b0110011};
      end
      CAT_MULDIV: begin
        ins = {7'b0000001, rs2, rs1, funct3, rd, 7'b0110011};
      end
      CAT_MAC4: begin
        ins = {7'b0000000, rs2, rs1, 3'b000, rd, 7'b0001011}; // CUSTOM-0 mac4.s8
      end
      CAT_LOAD: begin
        ins = {imm12, rs1, funct3, rd, 7'b0000011};
      end
      CAT_STORE: begin
        ins = {imm12[11:5], rs2, rs1, funct3, imm12[4:0], 7'b0100011};
      end
      CAT_BRANCH: begin
        br_imm = 13'(fwd_offset * 4);
        ins = {br_imm[12], br_imm[10:5], rs2, rs1, funct3, br_imm[4:1], br_imm[11], 7'b1100011};
      end
      CAT_JAL: begin
        jal_imm = 21'(fwd_offset * 4);
        ins = {jal_imm[20], jal_imm[10:1], jal_imm[11], jal_imm[19:12], rd, 7'b1101111};
      end
      CAT_JALR: begin
        eff_imm12 = 12'(fwd_offset * 4);
        ins = {eff_imm12, rs1, 3'b000, rd, 7'b1100111};
      end
      CAT_LUI: begin
        ins = {imm20, rd, 7'b0110111};
      end
      CAT_AUIPC: begin
        ins = {imm20, rd, 7'b0010111};
      end
      CAT_CSR: begin
        logic [11:0] csr_addr;
        case (csr_idx & 3)
          0: csr_addr = 12'hB00; // mcycle
          1: csr_addr = 12'hB02; // minstret
          2: csr_addr = 12'hB80; // mcycleh
          default: csr_addr = 12'hC02; // instret alias
        endcase
        ins = {csr_addr, 5'd0, 3'b010, rd, 7'b1110011}; // CSRRS rd, csr, x0
      end
      default: ins = INSTR_NOP;
    endcase
    return ins;
  endfunction
endclass

class rv32_program_item extends uvm_sequence_item;
  `uvm_object_utils(rv32_program_item)

  int          seq_id;
  logic [31:0] instr_mem [$];

  function new(string name = "rv32_program_item");
    super.new(name);
  endfunction
endclass

class spi_txn_item extends uvm_sequence_item;
  `uvm_object_utils(spi_txn_item)

  rand logic [7:0]  cmd;
  rand logic [15:0] addr;
  rand int          burst_len;
  rand logic [7:0]  ctrl_byte;
  rand logic [7:0]  wbytes [16];
  logic [7:0]       rbytes [16];
  rand int          sclk_half_ns; // Randomize SPI frequency (~6 MHz to ~16 MHz async)

  function new(string name = "spi_txn_item");
    super.new(name);
  endfunction

  constraint c_spi {
    cmd inside {8'h01, 8'h02, 8'h03, 8'h04}; // WRITE_DRAM, READ_DRAM, WRITE_CTRL, READ_STATUS
    addr inside {[16'h0800:16'h08E0]};       // Upper DRAM region disjoint from CPU [0x0000:0x00FF]
    burst_len inside {[1:8]};
    ctrl_byte[7:3] == 5'd0;
    sclk_half_ns inside {35, 48, 63, 77};
  }
endclass
