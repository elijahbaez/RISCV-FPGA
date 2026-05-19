// Constrained-Random CPU Program & Virtual SPI Master Sequences for Phase 5 UVM

class rv32_rand_prog_seq extends uvm_sequence #(rv32_program_item);
  `uvm_object_utils(rv32_rand_prog_seq)

  int seq_id = 0;
  int num_random_instrs = 600;

  function new(string name = "rv32_rand_prog_seq");
    super.new(name);
  endfunction

  // Emit AUIPC/ADDI or LUI/ADDI 32-bit constant load
  function void emit_li(ref logic [31:0] q[$], input logic [4:0] rd, input logic [31:0] val);
    logic [19:0] hi;
    logic [11:0] lo;
    lo = val[11:0];
    hi = val[31:12] + (lo[11] ? 20'd1 : 20'd0);
    q.push_back({hi, rd, 7'b0110111});               // LUI rd, hi
    q.push_back({lo, rd, 3'b000, rd, 7'b0010011});   // ADDI rd, rd, lo
  endfunction

  virtual task body();
    rv32_program_item prog = rv32_program_item::type_id::create($sformatf("prog_%0d", seq_id));
    rv32_instr_item   it   = rv32_instr_item::type_id::create("it");
    int lock_branch_until = 0;
    int cur_word;
    int extra_off;
    prog.seq_id = seq_id;

    // 1. Register initialization prelude:
    //    x7 = 0x1000_0000 DRAM base
    //    x8..x11 = INT8/INT32 boundary test values (0x7F/0x80 saturation boundaries)
    emit_li(prog.instr_mem, 5'd7,  32'h1000_0000);
    emit_li(prog.instr_mem, 5'd8,  32'h7F7F_7F7F);
    emit_li(prog.instr_mem, 5'd9,  32'h8080_8080);
    emit_li(prog.instr_mem, 5'd10, 32'h7F80_7F80);
    emit_li(prog.instr_mem, 5'd11, 32'h8000_0000);
    emit_li(prog.instr_mem, 5'd1,  32'h0102_FEFC);
    emit_li(prog.instr_mem, 5'd2,  32'h7FFF_FFFF);
    emit_li(prog.instr_mem, 5'd3,  32'h0000_0000);
    emit_li(prog.instr_mem, 5'd4,  32'h1234_5678);
    emit_li(prog.instr_mem, 5'd5,  32'hFFFF_FF81);
    emit_li(prog.instr_mem, 5'd6,  32'h0000_0007);

    // Pre-initialize lower DRAM scratchpad words [0..63] via SW so initial random loads are deterministic
    for (int w = 0; w < 64; w++) begin
      logic [11:0] off = 12'(w * 4);
      logic [4:0]  src = 5'(1 + (w % 6));
      prog.instr_mem.push_back({off[11:5], src, 5'd7, 3'b010, off[4:0], 7'b0100011});
    end

    // 2. Generate constrained-random RV32IM + mac4.s8 + CSR body with explicit load-use & mac4 bursts
    for (int i = 0; i < num_random_instrs; i++) begin
      cur_word = prog.instr_mem.size();
      if (!it.randomize() with {
        if (cur_word < lock_branch_until) {
          !(cat inside {CAT_BRANCH, CAT_JAL, CAT_JALR});
        }
      }) begin
        `uvm_fatal("SEQ", "Randomization failed for rv32_instr_item")
      end

      if (it.cat == CAT_BRANCH || it.cat == CAT_JAL || it.cat == CAT_JALR) begin
        extra_off = (it.cat == CAT_JALR) ? 1 : 0; // Account for preceding AUIPC word
        lock_branch_until = cur_word + extra_off + int'(it.fwd_offset) + 1;
      end

      // For JALR, seed x13 cleanly with current PC right before JALR so target PC+offset stays in-bounds
      if (it.cat == CAT_JALR) begin
        prog.instr_mem.push_back({20'd0, 5'd13, 7'b0010111}); // AUIPC x13, 0
        // Next word is JALR rd, fwd_offset*4(x13) -> jumps cleanly forward 2..5 words
        prog.instr_mem.push_back(it.encode(i));
        continue;
      end

      prog.instr_mem.push_back(it.encode(i));

      // Inject guaranteed load-use pair when CAT_LOAD writes to x1..x6
      if ((it.cat == CAT_LOAD) && (it.rd != 5'd0) && (i + 1 < num_random_instrs)) begin
        rv32_instr_item dep = rv32_instr_item::type_id::create("dep");
        if (!dep.randomize() with {
          cat inside {CAT_OP_REG, CAT_MAC4, CAT_MULDIV};
          rs1 == local::it.rd;
        }) begin
          `uvm_fatal("SEQ", "Dependent load-use randomization failed")
        end
        prog.instr_mem.push_back(dep.encode(i));
        i++;
      end
    end

    // 3. NOP landing pad so any forward branch/JAL/JALR near end lands before EBREAK
    repeat (8) prog.instr_mem.push_back(INSTR_NOP);
    prog.instr_mem.push_back(32'h0010_0073); // EBREAK

    start_item(prog);
    finish_item(prog);
  endtask
endclass

class spi_rand_burst_seq extends uvm_sequence #(spi_txn_item);
  `uvm_object_utils(spi_rand_burst_seq)

  int num_txns = 40;

  function new(string name = "spi_rand_burst_seq");
    super.new(name);
  endfunction

  virtual task body();
    for (int i = 0; i < num_txns; i++) begin
      spi_txn_item tr = spi_txn_item::type_id::create($sformatf("spi_tr_%0d", i));
      if (!tr.randomize()) `uvm_fatal("SPI_SEQ", "SPI txn randomize failed")
      // Force initial writes before reads so shadow DRAM has populated locations
      if (i < 10) tr.cmd = 8'h01;
      start_item(tr);
      finish_item(tr);
    end
  endtask
endclass
