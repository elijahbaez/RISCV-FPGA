// Phase 5 UVM Monitors, Drivers & Observation Packets

class rv32_obs_pkt extends uvm_object;
  `uvm_object_utils(rv32_obs_pkt)

  typedef enum int {
    OBS_PROG_START = 0,
    OBS_WB_RETIRE  = 1,
    OBS_DMEM_WRITE = 2,
    OBS_PIPE_EVT   = 3,
    OBS_PROG_DONE  = 4
  } obs_kind_e;

  obs_kind_e   kind;
  int          seq_id;
  logic [31:0] instr_mem [$];

  // Retirement / Store fields
  logic [31:0] wb_pc;
  logic        wb_rf_we;
  logic [4:0]  wb_rd_addr;
  logic [31:0] wb_rd_data;
  logic [3:0]  dmem_we;
  logic [31:0] dmem_addr;
  logic [31:0] dmem_wdata;

  // Coverage / pipeline hazard event fields
  logic        ex_valid;
  logic [6:0]  id_opcode;
  logic [2:0]  id_funct3;
  logic        id_is_mac4;
  logic        id_is_muldiv;
  fwd_sel_e    ex_fwd_a;
  fwd_sel_e    ex_fwd_b;
  fwd_sel_e    ex_fwd_c;
  logic        pc_en;
  logic        ex_stall;
  logic        ex_redirect;
  logic        flush_id_ex;

  function new(string name = "rv32_obs_pkt");
    super.new(name);
  endfunction
endclass

class spi_obs_pkt extends uvm_object;
  `uvm_object_utils(spi_obs_pkt)

  logic [7:0]  cmd;
  logic [15:0] addr;
  int          burst_len;
  logic [7:0]  ctrl_byte;
  logic [7:0]  wbytes [16];
  logic [7:0]  rbytes [16];
  logic [7:0]  status_byte;
  logic [7:0]  rx_cnt_byte;
  logic [7:0]  id_byte;
  logic        irq_seen;
  logic [2:0]  fsm_state;

  function new(string name = "spi_obs_pkt");
    super.new(name);
  endfunction
endclass

class rv32_driver extends uvm_driver #(rv32_program_item);
  `uvm_component_utils(rv32_driver)

  virtual rv32_pipe_if vif;
  uvm_analysis_port #(rv32_obs_pkt) drv_ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    drv_ap = new("drv_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual rv32_pipe_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("DRV", "Missing virtual rv32_pipe_if")
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    rv32_program_item prog;
    vif.rst        <= 1'b1;
    vif.load_start <= 1'b0;
    vif.load_we    <= 1'b0;
    vif.load_addr  <= 13'd0;
    vif.load_wdata <= 32'd0;
    vif.load_done  <= 1'b0;

    repeat (5) @(posedge vif.clk);

    forever begin
      seq_item_port.get_next_item(prog);

      // Hold core in reset while loading instruction memory & resetting golden ISS
      @(negedge vif.clk);
      vif.rst        <= 1'b1;
      vif.load_start <= 1'b1;
      vif.load_done  <= 1'b0;

      // Publish program image to scoreboard BEFORE releasing CPU reset
      begin
        rv32_obs_pkt pkt = rv32_obs_pkt::type_id::create("prog_start");
        pkt.kind      = rv32_obs_pkt::OBS_PROG_START;
        pkt.seq_id    = prog.seq_id;
        pkt.instr_mem = prog.instr_mem;
        drv_ap.write(pkt);
      end

      // Clear remaining IRAM words to NOP (prevents stale instructions past EBREAK)
      for (int i = 0; i < prog.instr_mem.size(); i++) begin
        @(negedge vif.clk);
        vif.load_start <= 1'b0;
        vif.load_we    <= 1'b1;
        vif.load_addr  <= 13'(i);
        vif.load_wdata <= prog.instr_mem[i];
      end
      @(negedge vif.clk);
      vif.load_we   <= 1'b0;
      vif.load_done <= 1'b1;
      repeat (3) @(posedge vif.clk);

      // Release reset cleanly
      @(negedge vif.clk);
      vif.rst       <= 1'b0;
      vif.load_done <= 1'b0;

      // Wait for EBREAK halt with bounded watchdog
      begin
        int cyc = 0;
        while (!vif.dbg_halt && cyc < 50000) begin
          @(posedge vif.clk);
          cyc++;
          if (vif.dbg_illegal) begin
            `uvm_fatal("DRV", $sformatf("Illegal instruction encountered at seq %0d PC=%h",
                                        prog.seq_id, vif.wb_pc))
          end
        end
        if (!vif.dbg_halt) begin
          `uvm_fatal("DRV", $sformatf("Timeout waiting for EBREAK on seq %0d after %0d cyc",
                                      prog.seq_id, cyc))
        end
      end

      begin
        rv32_obs_pkt done_pkt = rv32_obs_pkt::type_id::create("prog_done");
        done_pkt.kind   = rv32_obs_pkt::OBS_PROG_DONE;
        done_pkt.seq_id = prog.seq_id;
        drv_ap.write(done_pkt);
      end

      seq_item_port.item_done();
    end
  endtask
endclass

class rv32_monitor extends uvm_monitor;
  `uvm_component_utils(rv32_monitor)

  virtual rv32_pipe_if vif;
  uvm_analysis_port #(rv32_obs_pkt) mon_ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    mon_ap = new("mon_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual rv32_pipe_if)::get(this, "", "vif", vif)) begin
      `uvm_fatal("MON", "Missing virtual rv32_pipe_if")
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      @(posedge vif.clk);
      #1;
      if (!vif.rst && !vif.dbg_halt) begin
        // Capture pipeline coverage sample every active cycle
        rv32_obs_pkt cpkt = rv32_obs_pkt::type_id::create("pipe_evt");
        cpkt.kind         = rv32_obs_pkt::OBS_PIPE_EVT;
        cpkt.ex_valid     = vif.ex_valid;
        cpkt.id_opcode    = vif.id_opcode;
        cpkt.id_funct3    = vif.id_funct3;
        cpkt.id_is_mac4   = vif.id_is_mac4;
        cpkt.id_is_muldiv = vif.id_is_muldiv;
        cpkt.ex_fwd_a     = vif.ex_fwd_a;
        cpkt.ex_fwd_b     = vif.ex_fwd_b;
        cpkt.ex_fwd_c     = vif.ex_fwd_c;
        cpkt.pc_en        = vif.pc_en;
        cpkt.ex_stall     = vif.ex_stall;
        cpkt.ex_redirect  = vif.ex_redirect;
        cpkt.flush_id_ex  = vif.flush_id_ex;
        mon_ap.write(cpkt);

        // Capture DMEM writes
        if (vif.dmem_en && (|vif.dmem_we)) begin
          rv32_obs_pkt mpkt = rv32_obs_pkt::type_id::create("dmem_wr");
          mpkt.kind       = rv32_obs_pkt::OBS_DMEM_WRITE;
          mpkt.dmem_we    = vif.dmem_we;
          mpkt.dmem_addr  = vif.dmem_addr;
          mpkt.dmem_wdata = vif.dmem_wdata;
          mon_ap.write(mpkt);
        end

        // Capture retired WB instructions
        if (vif.wb_valid) begin
          rv32_obs_pkt wpkt = rv32_obs_pkt::type_id::create("wb_ret");
          wpkt.kind       = rv32_obs_pkt::OBS_WB_RETIRE;
          wpkt.wb_pc      = vif.wb_pc;
          wpkt.wb_rf_we   = vif.wb_rf_we;
          wpkt.wb_rd_addr = vif.wb_rd_addr;
          wpkt.wb_rd_data = vif.wb_rd_data;
          mon_ap.write(wpkt);
        end
      end
    end
  endtask
endclass

class spi_driver extends uvm_driver #(spi_txn_item);
  `uvm_component_utils(spi_driver)

  virtual spi_pin_if svif;
  uvm_analysis_port #(spi_obs_pkt) spi_ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    spi_ap = new("spi_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual spi_pin_if)::get(this, "", "svif", svif)) begin
      `uvm_fatal("SPI_DRV", "Missing virtual spi_pin_if")
    end
  endfunction

  task automatic xfer_byte(input logic [7:0] tx, output logic [7:0] rx, input int half_ns);
    rx = 8'h00;
    for (int b = 7; b >= 0; b--) begin
      svif.spi_mosi <= tx[b];
      #(half_ns);
      svif.spi_sclk <= 1'b1;
      #(half_ns / 2);
      rx[b] = svif.spi_miso;
      #(half_ns - (half_ns / 2));
      svif.spi_sclk <= 1'b0;
    end
  endtask

  virtual task run_phase(uvm_phase phase);
    spi_txn_item tr;
    logic [7:0]  rx_dummy;

    svif.rst_sys      <= 1'b1;
    svif.spi_cs_n     <= 1'b1;
    svif.spi_sclk     <= 1'b0;
    svif.spi_mosi     <= 1'b0;
    svif.cpu_done_set <= 1'b0;
    svif.cpu_done_clr <= 1'b0;

    repeat (6) @(posedge svif.clk_sys);
    @(negedge svif.clk_sys);
    svif.rst_sys <= 1'b0;
    repeat (4) @(posedge svif.clk_sys);

    forever begin
      seq_item_port.get_next_item(tr);

      begin
        spi_obs_pkt obs = spi_obs_pkt::type_id::create("spi_obs");
        obs.cmd       = tr.cmd;
        obs.addr      = tr.addr;
        obs.burst_len = tr.burst_len;
        obs.ctrl_byte = tr.ctrl_byte;
        obs.wbytes    = tr.wbytes;

        svif.spi_cs_n <= 1'b0;
        #70;
        xfer_byte(tr.cmd, rx_dummy, tr.sclk_half_ns);

        case (tr.cmd)
          8'h01: begin // WRITE_DRAM
            xfer_byte(tr.addr[15:8], rx_dummy, tr.sclk_half_ns);
            xfer_byte(tr.addr[7:0],  rx_dummy, tr.sclk_half_ns);
            for (int i = 0; i < tr.burst_len; i++) begin
              xfer_byte(tr.wbytes[i], rx_dummy, tr.sclk_half_ns);
            end
          end
          8'h02: begin // READ_DRAM
            xfer_byte(tr.addr[15:8], rx_dummy, tr.sclk_half_ns);
            xfer_byte(tr.addr[7:0],  rx_dummy, tr.sclk_half_ns);
            xfer_byte(8'h00,         rx_dummy, tr.sclk_half_ns);
            for (int i = 0; i < tr.burst_len; i++) begin
              xfer_byte(8'h00, obs.rbytes[i], tr.sclk_half_ns);
            end
          end
          8'h03: begin // WRITE_CTRL
            xfer_byte(tr.ctrl_byte, rx_dummy, tr.sclk_half_ns);
          end
          8'h04: begin // READ_STATUS
            xfer_byte(8'h00, rx_dummy,        tr.sclk_half_ns);
            xfer_byte(8'h00, obs.status_byte, tr.sclk_half_ns);
            xfer_byte(8'h00, obs.rx_cnt_byte, tr.sclk_half_ns);
            xfer_byte(8'h00, obs.id_byte,     tr.sclk_half_ns);
          end
          default: ;
        endcase

        #70;
        svif.spi_cs_n <= 1'b1;
        repeat (4) @(posedge svif.clk_sys);

        // If host set start_req=1, exercise MMIO cpu_done_set handshake & DONE IRQ
        if (tr.cmd == 8'h03 && tr.ctrl_byte[0]) begin
          @(negedge svif.clk_sys);
          svif.cpu_done_set <= 1'b1;
          @(negedge svif.clk_sys);
          svif.cpu_done_set <= 1'b0;
          @(posedge svif.clk_sys);
          #1;
          obs.irq_seen = svif.spi_done_irq;
        end else begin
          obs.irq_seen = svif.spi_done_irq;
        end

        obs.fsm_state = svif.spi_fsm_state;
        spi_ap.write(obs);
      end

      seq_item_port.item_done();
    end
  endtask
endclass
