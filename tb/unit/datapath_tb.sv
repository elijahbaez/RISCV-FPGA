// Unit testbench for pc_reg, imm_gen, regfile, alu, control_unit
`timescale 1ns/1ps
module datapath_tb;
  import rv32_pkg::*;

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  // pc_reg
  logic        pc_rst, pc_en;
  logic [31:0] pc_next, pc_out;
  pc_reg u_pc (.clk(clk), .rst(pc_rst), .en(pc_en), .pc_next(pc_next), .pc(pc_out));

  // imm_gen
  logic [31:0] imm_instr, imm_out;
  imm_type_e   imm_type;
  imm_gen u_imm (.instr_upper(imm_instr[31:7]), .imm_type(imm_type), .imm(imm_out));

  // regfile
  logic        rf_rst, rf_we;
  logic [4:0]  rf_rd, rf_rs1, rf_rs2;
  logic [31:0] rf_wdata, rf_r1, rf_r2, rf_r3;
  regfile u_rf (
    .clk(clk), .rst(rf_rst), .we(rf_we),
    .rd_addr(rf_rd), .rd_data(rf_wdata),
    .rs1_addr(rf_rs1), .rs2_addr(rf_rs2), .rs3_addr(rf_rd),
    .rs1_data(rf_r1), .rs2_data(rf_r2), .rs3_data(rf_r3)
  );

  // alu
  logic [31:0] alu_a, alu_b, alu_res;
  alu_op_e     alu_op;
  logic        alu_eq, alu_lt, alu_ltu;
  alu u_alu (.op_a(alu_a), .op_b(alu_b), .alu_op(alu_op), .result(alu_res), .eq(alu_eq), .lt(alu_lt), .ltu(alu_ltu));

  // control_unit
  logic [6:0] cu_op, cu_f7;
  logic [2:0] cu_f3;
  imm_type_e  cu_imm;
  alu_op_e    cu_alu;
  wb_sel_e    cu_wb;
  logic       cu_a_pc, cu_b_imm, cu_we, cu_mr, cu_mw, cu_br, cu_jal, cu_jalr, cu_ebrk, cu_ill;
  logic       cu_muldiv, cu_mac4, cu_csr, cu_urs1, cu_urs2, cu_urd;
  muldiv_op_e cu_md_op;
  control_unit u_cu (
    .opcode(cu_op), .funct3(cu_f3), .funct7(cu_f7),
    .imm_type(cu_imm), .alu_op(cu_alu),
    .alu_src_a_pc(cu_a_pc), .alu_src_b_imm(cu_b_imm),
    .rf_we(cu_we), .wb_sel(cu_wb),
    .mem_read(cu_mr), .mem_write(cu_mw),
    .is_branch(cu_br), .is_jal(cu_jal), .is_jalr(cu_jalr),
    .is_muldiv(cu_muldiv), .muldiv_op(cu_md_op),
    .is_mac4(cu_mac4), .is_csr(cu_csr),
    .uses_rs1(cu_urs1), .uses_rs2(cu_urs2), .uses_rd(cu_urd),
    .is_ebreak(cu_ebrk), .illegal_instr(cu_ill)
  );

  initial begin
    // Silence unused-bit lint on lower 7 bits of imm_instr
    imm_instr = 32'd0;
    imm_type  = IMM_I;

    // 1. Test pc_reg
    pc_rst = 1'b1; pc_en = 1'b0; pc_next = 32'h0000_0004;
    @(posedge clk); #1;
    assert (pc_out === 32'h0000_0000) else $fatal(1, "PC reset failed");
    pc_rst = 1'b0; pc_en = 1'b0; pc_next = 32'h0000_0008;
    @(posedge clk); #1;
    assert (pc_out === 32'h0000_0000) else $fatal(1, "PC hold failed");
    pc_en = 1'b1;
    @(posedge clk); #1;
    assert (pc_out === 32'h0000_0008) else $fatal(1, "PC update failed");

    // 2. Test imm_gen (use all bits of imm_instr including [6:0] check)
    imm_instr = 32'hFFF0_0093; // ADDI x1, x0, -1
    imm_type  = IMM_I; #1;
    assert (imm_out === 32'hFFFF_FFFF && imm_instr[6:0] == 7'h13) else $fatal(1, "IMM_I failed: %h", imm_out);

    imm_instr = 32'hFE11_2E23; // SW x1, -4(x2)
    imm_type  = IMM_S; #1;
    assert (imm_out === 32'hFFFF_FFFC) else $fatal(1, "IMM_S failed: %h", imm_out);

    imm_instr = 32'hFE00_0EE3; // BEQ x0, x0, -4
    imm_type  = IMM_B; #1;
    assert (imm_out === 32'hFFFF_FFFC) else $fatal(1, "IMM_B failed: %h", imm_out);

    imm_instr = 32'h1234_50B7; // LUI x1, 0x12345
    imm_type  = IMM_U; #1;
    assert (imm_out === 32'h1234_5000) else $fatal(1, "IMM_U failed: %h", imm_out);

    imm_instr = 32'hFFDFF0EF; // JAL x1, -4
    imm_type  = IMM_J; #1;
    assert (imm_out === 32'hFFFF_FFFC) else $fatal(1, "IMM_J failed: %h", imm_out);

    // 3. Test regfile x0 hardwiring & r/w
    rf_rst = 1'b1; rf_we = 1'b0; rf_rd = 5'd0; rf_wdata = 32'd0; rf_rs1 = 5'd0; rf_rs2 = 5'd5;
    @(posedge clk); #1;
    rf_rst = 1'b0;

    // Attempt write to x0
    @(negedge clk);
    rf_we = 1'b1; rf_rd = 5'd0; rf_wdata = 32'hDEAD_BEEF;
    @(posedge clk); #1;
    assert (rf_r1 === 32'd0) else $fatal(1, "x0 hardwire failed: %h", rf_r1);

    // Write to x5 and read back
    @(negedge clk);
    rf_rd = 5'd5; rf_wdata = 32'hCAFE_1234;
    @(posedge clk); #1;
    assert (rf_r2 === 32'hCAFE_1234 && rf_r3 === 32'hCAFE_1234) else $fatal(1, "x5 r/w failed: %h", rf_r2);

    // 4. Test ALU
    alu_a = 32'hFFFF_FFFC; // -4
    alu_b = 32'd2;
    alu_op = ALU_ADD; #1; assert (alu_res === 32'hFFFF_FFFE) else $fatal(1, "ALU_ADD failed");
    alu_op = ALU_SUB; #1; assert (alu_res === 32'hFFFF_FFFA) else $fatal(1, "ALU_SUB failed");
    alu_op = ALU_SLT; #1; assert (alu_res === 32'd1 && alu_lt === 1'b1) else $fatal(1, "ALU_SLT failed");
    alu_op = ALU_SLTU; #1; assert (alu_res === 32'd0 && alu_ltu === 1'b0) else $fatal(1, "ALU_SLTU failed");
    alu_op = ALU_SRA; #1; assert (alu_res === 32'hFFFF_FFFF) else $fatal(1, "ALU_SRA failed: %h", alu_res);
    alu_op = ALU_SRL; #1; assert (alu_res === 32'h3FFF_FFFF) else $fatal(1, "ALU_SRL failed: %h", alu_res);
    alu_op = ALU_COPY_B; #1; assert (alu_res === 32'd2) else $fatal(1, "ALU_COPY_B failed");
    alu_a = 32'd7; alu_b = 32'd7; alu_op = ALU_XOR; #1;
    assert (alu_res === 32'd0 && alu_eq === 1'b1) else $fatal(1, "ALU_XOR/eq failed");

    // 5. Test control_unit
    cu_op = OP_REG; cu_f3 = 3'b000; cu_f7 = 7'b010_0000; #1; // SUB
    assert (!cu_ill && cu_we && !cu_b_imm && cu_alu == ALU_SUB && cu_wb == WB_ALU) else $fatal(1, "CU SUB failed");

    cu_op = OP_LOAD; cu_f3 = F3_WORD; cu_f7 = 7'd0; #1; // LW
    assert (!cu_ill && cu_we && cu_mr && !cu_mw && cu_b_imm && cu_wb == WB_MEM) else $fatal(1, "CU LW failed");

    cu_op = OP_STORE; cu_f3 = F3_BYTE; cu_f7 = 7'd0; #1; // SB
    assert (!cu_ill && !cu_we && !cu_mr && cu_mw && cu_imm == IMM_S) else $fatal(1, "CU SB failed");

    cu_op = OP_JAL; cu_f3 = 3'd0; cu_f7 = 7'd0; #1;
    assert (!cu_ill && cu_we && cu_jal && cu_wb == WB_PC4 && cu_imm == IMM_J) else $fatal(1, "CU JAL failed");

    cu_op = OP_JALR; cu_f3 = 3'd0; cu_f7 = 7'd0; #1;
    assert (!cu_ill && cu_we && cu_jalr && cu_wb == WB_PC4 && cu_imm == IMM_I) else $fatal(1, "CU JALR failed");

    cu_op = OP_BRANCH; cu_f3 = F3_BNE; cu_f7 = 7'd0; #1;
    assert (!cu_ill && !cu_we && cu_br && cu_imm == IMM_B) else $fatal(1, "CU BNE failed");

    cu_op = OP_AUIPC; cu_f3 = 3'd0; cu_f7 = 7'd0; #1;
    assert (!cu_ill && cu_we && cu_a_pc && cu_b_imm && cu_alu == ALU_ADD) else $fatal(1, "CU AUIPC failed");

    cu_op = OP_SYSTEM; cu_f3 = 3'd0; cu_f7 = 7'd0; #1;
    assert (!cu_ill && cu_ebrk && !cu_we) else $fatal(1, "CU SYSTEM failed");

    cu_op = 7'b111_1111; cu_f3 = 3'd0; cu_f7 = 7'd0; #1; // Invalid opcode
    assert (cu_ill && !cu_we && !cu_mw && !cu_mr && !cu_muldiv && !cu_mac4 && !cu_csr && !cu_urs1 && !cu_urs2 && !cu_urd && cu_md_op == MULDIV_MUL) else $fatal(1, "CU illegal check failed");

    $display("[PASS] datapath_tb: pc_reg, imm_gen, regfile, alu, control_unit verified.");
    $finish;
  end

endmodule
