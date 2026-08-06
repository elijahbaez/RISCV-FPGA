// Phase 5 UVM Package: Constrained-Random RV32IM + mac4.s8 + Virtual SPI Regression
`timescale 1ns/1ps

package rv32_uvm_pkg;
  import uvm_pkg::*;
  import rv32_pkg::*;
  `include "uvm_macros.svh"

  `include "rv32_uvm_items.svh"
  `include "rv32_uvm_seqs.svh"
  `include "rv32_uvm_agents.svh"
  `include "rv32_uvm_scb_cov.svh"

  class rv32_env extends uvm_env;
    `uvm_component_utils(rv32_env)

    uvm_sequencer #(rv32_program_item) cpu_seqr;
    rv32_driver                        cpu_drv;
    rv32_monitor                       cpu_mon;

    uvm_sequencer #(spi_txn_item)      spi_seqr;
    spi_driver                         spi_drv;

    rv32_golden_scoreboard             scb;
    rv32_coverage                      cov;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      cpu_seqr = uvm_sequencer#(rv32_program_item)::type_id::create("cpu_seqr", this);
      cpu_drv  = rv32_driver::type_id::create("cpu_drv", this);
      cpu_mon  = rv32_monitor::type_id::create("cpu_mon", this);
      spi_seqr = uvm_sequencer#(spi_txn_item)::type_id::create("spi_seqr", this);
      spi_drv  = spi_driver::type_id::create("spi_drv", this);
      scb      = rv32_golden_scoreboard::type_id::create("scb", this);
      cov      = rv32_coverage::type_id::create("cov", this);
    endfunction

    virtual function void connect_phase(uvm_phase phase);
      super.connect_phase(phase);
      cpu_drv.seq_item_port.connect(cpu_seqr.seq_item_export);
      cpu_drv.drv_ap.connect(scb.cpu_imp);
      cpu_mon.mon_ap.connect(scb.cpu_imp);
      cpu_mon.mon_ap.connect(cov.analysis_export);

      spi_drv.seq_item_port.connect(spi_seqr.seq_item_export);
      spi_drv.spi_ap.connect(scb.spi_imp);
      spi_drv.spi_ap.connect(cov.spi_cov_imp);
    endfunction
  endclass

  class rv32_stress_test extends uvm_test;
    `uvm_component_utils(rv32_stress_test)

    rv32_env env;
    int      num_prog_blocks = 22; // 22 * ~530 retired instrs = ~11,600+ retired instructions/seed

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      int cli_blocks;
      super.build_phase(phase);
      env = rv32_env::type_id::create("env", this);
      if ($value$plusargs("UVM_BLOCKS=%d", cli_blocks)) begin
        num_prog_blocks = cli_blocks;
      end
    endfunction

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);

      fork
        // 1. CPU constrained-random RV32IM + mac4.s8 + hazard + CSR sequences
        begin
          for (int b = 0; b < num_prog_blocks; b++) begin
            rv32_rand_prog_seq cseq = rv32_rand_prog_seq::type_id::create($sformatf("cseq_%0d", b));
            cseq.seq_id            = b;
            cseq.num_random_instrs = 600;
            cseq.start(env.cpu_seqr);
          end
        end

        // 2. Concurrent virtual ESP32-S3 Mode-0 SPI Master bursts
        begin
          spi_rand_burst_seq sseq = spi_rand_burst_seq::type_id::create("sseq");
          sseq.num_txns = 48;
          sseq.start(env.spi_seqr);
        end
      join

      phase.drop_objection(this);
    endtask

    virtual function void report_phase(uvm_phase phase);
      real cpu_cov, spi_cov, total_cov;
      super.report_phase(phase);
      cpu_cov   = env.cov.cg_cpu_pipe.get_inst_coverage();
      spi_cov   = env.cov.cg_spi.get_inst_coverage();
      total_cov = (cpu_cov + spi_cov) / 2.0;

      `uvm_info("REPORT", $sformatf(
        "REGRESSION SUMMARY: retired=%0d dmem_wr=%0d spi_txns=%0d mismatches=%0d | cpu_cov=%.2f%% spi_cov=%.2f%% avg=%.2f%%",
        env.scb.total_retired, env.scb.total_dmem_wr, env.scb.total_spi_txns,
        env.scb.total_mismatches, cpu_cov, spi_cov, total_cov), UVM_LOW)

      if (env.scb.total_mismatches != 0) begin
        `uvm_fatal("REPORT", $sformatf("FAILED with %0d scoreboard mismatches!", env.scb.total_mismatches))
      end
      if (env.scb.total_retired < 10000) begin
        `uvm_fatal("REPORT", $sformatf("Expected >= 10000 retired instructions, got %0d", env.scb.total_retired))
      end
      if (cpu_cov < 95.0 || spi_cov < 95.0) begin
        `uvm_fatal("REPORT", $sformatf("Functional coverage below 95%% threshold (cpu=%.2f%%, spi=%.2f%%)",
                                       cpu_cov, spi_cov))
      end
    endfunction
  endclass

endpackage
