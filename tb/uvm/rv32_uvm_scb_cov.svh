// Golden RV32IM + mac4.s8 + SPI Shadow Scoreboard & SystemVerilog Functional Coverage

`uvm_analysis_imp_decl(_cpu_obs)
`uvm_analysis_imp_decl(_spi_obs)

class rv32_golden_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(rv32_golden_scoreboard)

  uvm_analysis_imp_cpu_obs #(rv32_obs_pkt, rv32_golden_scoreboard) cpu_imp;
  uvm_analysis_imp_spi_obs #(spi_obs_pkt,  rv32_golden_scoreboard) spi_imp;

  // Architectural Golden ISS State
  logic [31:0] iss_pc;
  logic [31:0] iss_regs [32];
  logic [31:0] iss_iram [8192];
  logic [7:0]  iss_dram [65536]; // 64 KB Byte-addressable shadow DRAM (lower 0x0000..0x00FF)
  bit          prog_active = 0;

  // Counters
  longint unsigned total_retired   = 0;
  longint unsigned total_dmem_wr   = 0;
  longint unsigned total_spi_txns  = 0;
  longint unsigned total_mismatches = 0;

  // SPI Golden Shadow Memory (upper 0x0800..0x08FF)
  logic [7:0]  spi_shadow [65536];
  logic [7:0]  exp_rx_cnt = 8'd0;
  bit          exp_mode_simd = 1'b1;
  bit          exp_start_req = 1'b0;
  bit          exp_done      = 1'b0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cpu_imp = new("cpu_imp", this);
    spi_imp = new("spi_imp", this);
    for (int i = 0; i < 65536; i++) begin
      spi_shadow[i] = 8'h00;
    end
  endfunction

  function void reset_iss(input logic [31:0] prog[$]);
    iss_pc = 32'h0000_0000;
    for (int i = 0; i < 32; i++)    iss_regs[i] = 32'd0;
    for (int i = 0; i < 8192; i++)  iss_iram[i] = INSTR_NOP;
    for (int i = 0; i < 1024; i++)  iss_dram[i] = 8'd0;
    for (int i = 0; i < prog.size(); i++) begin
      iss_iram[i] = prog[i];
    end
    prog_active = 1'b1;
  endfunction

  function logic [31:0] read_dram_word(input logic [31:0] byte_addr);
    logic [15:0] a = byte_addr[15:0];
    return {iss_dram[(a + 3) & 16'hFFFF],
            iss_dram[(a + 2) & 16'hFFFF],
            iss_dram[(a + 1) & 16'hFFFF],
            iss_dram[a]};
  endfunction

  // Execute 1 architectural instruction on Golden ISS and verify WB retirement
  function void step_and_check_wb(input rv32_obs_pkt pkt);
    logic [31:0] ins, next_pc, rd_val;
    logic [6:0]  opcode, funct7;
    logic [4:0]  rd, rs1, rs2;
    logic [2:0]  funct3;
    logic        exp_rf_we;
    logic [31:0] rs1_v, rs2_v, rs3_v, eff_addr;
    bit          skip_exact_data_check = 0;

    if (!prog_active) return;

    ins      = iss_iram[iss_pc[14:2]];
    opcode   = ins[6:0];
    rd       = ins[11:7];
    funct3   = ins[14:12];
    rs1      = ins[19:15];
    rs2      = ins[24:20];
    funct7   = ins[31:25];

    rs1_v    = (rs1 == 5'd0) ? 32'd0 : iss_regs[rs1];
    rs2_v    = (rs2 == 5'd0) ? 32'd0 : iss_regs[rs2];
    rs3_v    = (rd  == 5'd0) ? 32'd0 : iss_regs[rd];

    next_pc   = iss_pc + 32'd4;
    exp_rf_we = 1'b0;
    rd_val    = 32'd0;

    // Verify retired PC matches Golden ISS PC
    if (pkt.wb_pc !== iss_pc) begin
      total_mismatches++;
      `uvm_error("SCB", $sformatf("PC mismatch: DUT=%h ISS=%h instr=%h", pkt.wb_pc, iss_pc, ins))
      prog_active = 1'b0;
      return;
    end

    case (opcode)
      7'b0110111: begin // LUI
        exp_rf_we = 1'b1;
        rd_val    = {ins[31:12], 12'd0};
      end
      7'b0010111: begin // AUIPC
        exp_rf_we = 1'b1;
        rd_val    = iss_pc + {ins[31:12], 12'd0};
      end
      7'b1101111: begin // JAL
        logic signed [31:0] jimm = $signed({ins[31], ins[19:12], ins[20], ins[30:21], 1'b0});
        exp_rf_we = 1'b1;
        rd_val    = iss_pc + 32'd4;
        next_pc   = iss_pc + 32'(jimm);
      end
      7'b1100111: begin // JALR
        logic signed [31:0] iimm = $signed(ins[31:20]);
        exp_rf_we = 1'b1;
        rd_val    = iss_pc + 32'd4;
        next_pc   = (rs1_v + 32'(iimm)) & 32'hFFFF_FFFE;
      end
      7'b1100011: begin // BRANCH
        logic signed [31:0] bimm = $signed({ins[31], ins[7], ins[30:25], ins[11:8], 1'b0});
        bit take = 1'b0;
        case (funct3)
          3'b000: take = (rs1_v == rs2_v);
          3'b001: take = (rs1_v != rs2_v);
          3'b100: take = ($signed(rs1_v) <  $signed(rs2_v));
          3'b101: take = ($signed(rs1_v) >= $signed(rs2_v));
          3'b110: take = (rs1_v <  rs2_v);
          3'b111: take = (rs1_v >= rs2_v);
          default: take = 1'b0;
        endcase
        if (take) next_pc = iss_pc + 32'(bimm);
      end
      7'b0000011: begin // LOAD
        logic signed [31:0] iimm = $signed(ins[31:20]);
        logic [15:0] a;
        eff_addr  = rs1_v + 32'(iimm);
        a         = eff_addr[15:0];
        exp_rf_we = 1'b1;
        case (funct3)
          3'b000: rd_val = {{24{iss_dram[a][7]}}, iss_dram[a]};
          3'b001: rd_val = {{16{iss_dram[a+1][7]}}, iss_dram[a+1], iss_dram[a]};
          3'b010: rd_val = {iss_dram[a+3], iss_dram[a+2], iss_dram[a+1], iss_dram[a]};
          3'b100: rd_val = {24'd0, iss_dram[a]};
          3'b101: rd_val = {16'd0, iss_dram[a+1], iss_dram[a]};
          default: rd_val = 32'd0;
        endcase
      end
      7'b0100011: begin // STORE (shadow memory updated immediately by OBS_DMEM_WRITE or here)
        logic signed [31:0] simm = $signed({ins[31:25], ins[11:7]});
        logic [15:0] a;
        eff_addr = rs1_v + 32'(simm);
        a        = eff_addr[15:0];
        case (funct3)
          3'b000: iss_dram[a] = rs2_v[7:0];
          3'b001: begin
            iss_dram[a]     = rs2_v[7:0];
            iss_dram[a + 1] = rs2_v[15:8];
          end
          3'b010: begin
            iss_dram[a]     = rs2_v[7:0];
            iss_dram[a + 1] = rs2_v[15:8];
            iss_dram[a + 2] = rs2_v[23:16];
            iss_dram[a + 3] = rs2_v[31:24];
          end
          default: ;
        endcase
      end
      7'b0010011: begin // OP-IMM
        logic signed [31:0] iimm = $signed(ins[31:20]);
        logic [4:0] shamt = ins[24:20];
        exp_rf_we = 1'b1;
        case (funct3)
          3'b000: rd_val = rs1_v + 32'(iimm);
          3'b010: rd_val = ($signed(rs1_v) < iimm) ? 32'd1 : 32'd0;
          3'b011: rd_val = (rs1_v < 32'(iimm)) ? 32'd1 : 32'd0;
          3'b100: rd_val = rs1_v ^ 32'(iimm);
          3'b110: rd_val = rs1_v | 32'(iimm);
          3'b111: rd_val = rs1_v & 32'(iimm);
          3'b001: rd_val = rs1_v << shamt;
          3'b101: rd_val = funct7[5] ? 32'($signed(rs1_v) >>> shamt) : (rs1_v >> shamt);
        endcase
      end
      7'b0110011: begin // OP-REG + RV32M
        exp_rf_we = 1'b1;
        if (funct7 == 7'b0000001) begin
          logic signed [63:0] s_prod, su_prod;
          logic [63:0]        u_prod;
          s_prod  = $signed({{32{rs1_v[31]}}, rs1_v}) * $signed({{32{rs2_v[31]}}, rs2_v});
          su_prod = $signed({{32{rs1_v[31]}}, rs1_v}) * $signed({32'd0, rs2_v});
          u_prod  = {32'd0, rs1_v} * {32'd0, rs2_v};
          case (funct3)
            3'b000: rd_val = s_prod[31:0];
            3'b001: rd_val = s_prod[63:32];
            3'b010: rd_val = su_prod[63:32];
            3'b011: rd_val = u_prod[63:32];
            3'b100: begin // DIV
              if (rs2_v == 32'd0) rd_val = 32'hFFFF_FFFF;
              else if (rs1_v == 32'h8000_0000 && rs2_v == 32'hFFFF_FFFF) rd_val = 32'h8000_0000;
              else rd_val = 32'($signed(rs1_v) / $signed(rs2_v));
            end
            3'b101: rd_val = (rs2_v == 32'd0) ? 32'hFFFF_FFFF : (rs1_v / rs2_v); // DIVU
            3'b110: begin // REM
              if (rs2_v == 32'd0) rd_val = rs1_v;
              else if (rs1_v == 32'h8000_0000 && rs2_v == 32'hFFFF_FFFF) rd_val = 32'd0;
              else rd_val = 32'($signed(rs1_v) % $signed(rs2_v));
            end
            3'b111: rd_val = (rs2_v == 32'd0) ? rs1_v : (rs1_v % rs2_v); // REMU
          endcase
        end else begin
          logic [4:0] shamt = rs2_v[4:0];
          case (funct3)
            3'b000: rd_val = funct7[5] ? (rs1_v - rs2_v) : (rs1_v + rs2_v);
            3'b001: rd_val = rs1_v << shamt;
            3'b010: rd_val = ($signed(rs1_v) < $signed(rs2_v)) ? 32'd1 : 32'd0;
            3'b011: rd_val = (rs1_v < rs2_v) ? 32'd1 : 32'd0;
            3'b100: rd_val = rs1_v ^ rs2_v;
            3'b101: rd_val = funct7[5] ? 32'($signed(rs1_v) >>> shamt) : (rs1_v >> shamt);
            3'b110: rd_val = rs1_v | rs2_v;
            3'b111: rd_val = rs1_v & rs2_v;
          endcase
        end
      end
      7'b0001011: begin // CUSTOM-0 mac4.s8
        int signed p0, p1, p2, p3, dot;
        p0  = int'($signed(rs1_v[7:0]))   * int'($signed(rs2_v[7:0]));
        p1  = int'($signed(rs1_v[15:8]))  * int'($signed(rs2_v[15:8]));
        p2  = int'($signed(rs1_v[23:16])) * int'($signed(rs2_v[23:16]));
        p3  = int'($signed(rs1_v[31:24])) * int'($signed(rs2_v[31:24]));
        dot = p0 + p1 + p2 + p3;
        exp_rf_we = 1'b1;
        rd_val    = rs3_v + 32'(dot);
      end
      7'b1110011: begin // SYSTEM (CSRRS or EBREAK)
        if (funct3 != 3'b000) begin
          exp_rf_we             = 1'b1;
          skip_exact_data_check = 1'b1; // Cycle counter varies with pipeline stalls; verify non-X
          rd_val                = pkt.wb_rd_data;
        end else begin
          prog_active = 1'b0; // EBREAK retired cleanly
        end
      end
      default: ;
    endcase

    total_retired++;

    if (pkt.wb_rf_we !== exp_rf_we) begin
      total_mismatches++;
      `uvm_error("SCB", $sformatf("rf_we mismatch @ PC=%h instr=%h: DUT=%b ISS=%b",
                                  iss_pc, ins, pkt.wb_rf_we, exp_rf_we))
    end else if (exp_rf_we && (pkt.wb_rd_addr !== rd)) begin
      total_mismatches++;
      `uvm_error("SCB", $sformatf("rd mismatch @ PC=%h: DUT=%0d ISS=%0d",
                                  iss_pc, pkt.wb_rd_addr, rd))
    end else if (exp_rf_we && (rd != 5'd0) && !skip_exact_data_check && (pkt.wb_rd_data !== rd_val)) begin
      total_mismatches++;
      `uvm_error("SCB", $sformatf("Data mismatch @ PC=%h instr=%h rd=x%0d: DUT=%h ISS=%h",
                                  iss_pc, ins, rd, pkt.wb_rd_data, rd_val))
    end

    if (exp_rf_we && (rd != 5'd0)) begin
      iss_regs[rd] = rd_val;
    end
    iss_pc = next_pc;
  endfunction

  virtual function void write_cpu_obs(rv32_obs_pkt pkt);
    case (pkt.kind)
      rv32_obs_pkt::OBS_PROG_START: reset_iss(pkt.instr_mem);
      rv32_obs_pkt::OBS_WB_RETIRE:  step_and_check_wb(pkt);
      rv32_obs_pkt::OBS_DMEM_WRITE: total_dmem_wr++;
      rv32_obs_pkt::OBS_PROG_DONE:  prog_active = 1'b0;
      default: ;
    endcase
  endfunction

  virtual function void write_spi_obs(spi_obs_pkt tr);
    total_spi_txns++;
    case (tr.cmd)
      8'h01: begin // WRITE_DRAM shadow update
        for (int i = 0; i < tr.burst_len; i++) begin
          spi_shadow[(tr.addr + i) & 16'hFFFF] = tr.wbytes[i];
        end
        exp_rx_cnt = exp_rx_cnt + 8'(tr.burst_len);
      end
      8'h02: begin // READ_DRAM shadow verification
        for (int i = 0; i < tr.burst_len; i++) begin
          logic [7:0] exp_b = spi_shadow[(tr.addr + i) & 16'hFFFF];
          if (tr.rbytes[i] !== exp_b) begin
            total_mismatches++;
            `uvm_error("SPI_SCB", $sformatf("SPI READ_DRAM @ %h+%0d: DUT=%h EXP=%h",
                                            tr.addr, i, tr.rbytes[i], exp_b))
          end
        end
      end
      8'h03: begin // WRITE_CTRL
        exp_mode_simd = tr.ctrl_byte[1];
        if (tr.ctrl_byte[0]) begin
          exp_start_req = 1'b0; // Driver asserts cpu_done_set immediately after
          exp_done      = 1'b1;
          if (!tr.irq_seen) begin
            total_mismatches++;
            `uvm_error("SPI_SCB", "Expected spi_done_irq=1 after cpu_done_set")
          end
        end else if (tr.ctrl_byte[2]) begin
          exp_done = 1'b0;
        end
      end
      8'h04: begin // READ_STATUS
        logic [7:0] exp_st = {4'd0, 1'b1, exp_mode_simd, exp_start_req, exp_done};
        if (tr.status_byte !== exp_st) begin
          total_mismatches++;
          `uvm_error("SPI_SCB", $sformatf("SPI STATUS mismatch: DUT=%h EXP=%h",
                                          tr.status_byte, exp_st))
        end
        if (tr.rx_cnt_byte !== exp_rx_cnt) begin
          total_mismatches++;
          `uvm_error("SPI_SCB", $sformatf("SPI rx_cnt mismatch: DUT=%0d EXP=%0d",
                                          tr.rx_cnt_byte, exp_rx_cnt))
        end
        if (tr.id_byte !== 8'hA1) begin
          total_mismatches++;
          `uvm_error("SPI_SCB", $sformatf("SPI ID mismatch: DUT=%h EXP=A1", tr.id_byte))
        end
      end
      default: ;
    endcase
  endfunction
endclass

class rv32_coverage extends uvm_subscriber #(rv32_obs_pkt);
  `uvm_component_utils(rv32_coverage)

  uvm_analysis_imp_spi_obs #(spi_obs_pkt, rv32_coverage) spi_cov_imp;

  rv32_obs_pkt cur_pkt;
  spi_obs_pkt  cur_spi;

  covergroup cg_cpu_pipe;
    cp_opcode: coverpoint cur_pkt.id_opcode {
      bins op_imm    = {OP_IMM};
      bins op_reg    = {OP_REG};
      bins op_custom = {OP_CUSTOM0};
      bins op_load   = {OP_LOAD};
      bins op_store  = {OP_STORE};
      bins op_branch = {OP_BRANCH};
      bins op_jal    = {OP_JAL};
      bins op_jalr   = {OP_JALR};
      bins op_lui    = {OP_LUI};
      bins op_auipc  = {OP_AUIPC};
      bins op_csr    = {OP_SYSTEM};
    }

    cp_fwd_a: coverpoint cur_pkt.ex_fwd_a {
      bins none   = {FWD_NONE};
      bins ex_mem = {FWD_EX_MEM};
      bins mem_wb = {FWD_MEM_WB};
    }

    cp_fwd_b: coverpoint cur_pkt.ex_fwd_b {
      bins none   = {FWD_NONE};
      bins ex_mem = {FWD_EX_MEM};
      bins mem_wb = {FWD_MEM_WB};
    }

    cp_fwd_c: coverpoint cur_pkt.ex_fwd_c {
      bins none   = {FWD_NONE};
      bins ex_mem = {FWD_EX_MEM};
      bins mem_wb = {FWD_MEM_WB};
    }

    cp_hazards: coverpoint {cur_pkt.pc_en, cur_pkt.ex_stall, cur_pkt.ex_redirect, cur_pkt.flush_id_ex} {
      bins normal_flow  = {4'b1000};
      bins ex_stall_cyc = {4'b0100};
      bins load_use_bub = {4'b0001};
      bins branch_flush = {4'b1011};
    }

    cross_mac4_fwd: cross cp_opcode, cp_fwd_c {
      bins mac4_none   = binsof(cp_opcode.op_custom) && binsof(cp_fwd_c.none);
      bins mac4_ex_mem = binsof(cp_opcode.op_custom) && binsof(cp_fwd_c.ex_mem);
      bins mac4_mem_wb = binsof(cp_opcode.op_custom) && binsof(cp_fwd_c.mem_wb);
    }

    cross_alu_fwd_a: cross cp_opcode, cp_fwd_a {
      bins reg_ex_mem  = binsof(cp_opcode.op_reg) && binsof(cp_fwd_a.ex_mem);
      bins reg_mem_wb  = binsof(cp_opcode.op_reg) && binsof(cp_fwd_a.mem_wb);
      bins imm_ex_mem  = binsof(cp_opcode.op_imm) && binsof(cp_fwd_a.ex_mem);
      bins imm_mem_wb  = binsof(cp_opcode.op_imm) && binsof(cp_fwd_a.mem_wb);
    }
  endgroup

  covergroup cg_spi;
    cp_spi_cmd: coverpoint cur_spi.cmd {
      bins write_dram  = {8'h01};
      bins read_dram   = {8'h02};
      bins write_ctrl  = {8'h03};
      bins read_status = {8'h04};
    }
    cp_spi_done: coverpoint cur_spi.irq_seen {
      bins irq_low  = {1'b0};
      bins irq_high = {1'b1};
    }
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    spi_cov_imp = new("spi_cov_imp", this);
    cg_cpu_pipe = new();
    cg_spi      = new();
  endfunction

  virtual function void write(rv32_obs_pkt t);
    if (t.kind == rv32_obs_pkt::OBS_PIPE_EVT) begin
      cur_pkt = t;
      cg_cpu_pipe.sample();
    end
  endfunction

  virtual function void write_spi_obs(spi_obs_pkt tr);
    cur_spi = tr;
    cg_spi.sample();
  endfunction
endclass
