// Unit testbench for iram.sv and dram.sv
`timescale 1ns/1ps
module bram_tb;

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  // IRAM signals
  logic        iram_en, iram_en_b;
  logic [12:0] iram_addr, iram_addr_b;
  logic [31:0] iram_rdata, iram_rdata_b;

  iram #(
    .DEPTH_WORDS (8192),
    .INIT_FILE   ("sim/unit/bram_init.hex")
  ) u_iram (
    .clk     (clk),
    .en      (iram_en),
    .addr    (iram_addr),
    .rdata   (iram_rdata),
    .en_b    (iram_en_b),
    .addr_b  (iram_addr_b),
    .rdata_b (iram_rdata_b)
  );

  // DRAM signals
  logic        dram_en_a, dram_en_b;
  logic [3:0]  dram_we_a, dram_we_b;
  logic [13:0] dram_addr_a, dram_addr_b;
  logic [31:0] dram_wdata_a, dram_wdata_b;
  logic [31:0] dram_rdata_a, dram_rdata_b;

  dram #(
    .DEPTH_WORDS (16384),
    .INIT_FILE   ("")
  ) u_dram (
    .clk     (clk),
    .en_a    (dram_en_a),
    .we_a    (dram_we_a),
    .addr_a  (dram_addr_a),
    .wdata_a (dram_wdata_a),
    .rdata_a (dram_rdata_a),
    .en_b    (dram_en_b),
    .we_b    (dram_we_b),
    .addr_b  (dram_addr_b),
    .wdata_b (dram_wdata_b),
    .rdata_b (dram_rdata_b)
  );

  initial begin
    iram_en      = 1'b0;
    iram_addr    = 13'd0;
    iram_en_b    = 1'b1;
    iram_addr_b  = 13'd3;
    dram_en_a    = 1'b0;
    dram_we_a    = 4'b0000;
    dram_addr_a  = 14'd0;
    dram_wdata_a = 32'd0;
    dram_en_b    = 1'b0;
    dram_we_b    = 4'b0000;
    dram_addr_b  = 14'd0;
    dram_wdata_b = 32'd0;

    // 1. Verify IRAM $readmemh and 1-cycle synchronous read
    @(negedge clk);
    iram_en   = 1'b1;
    iram_addr = 13'd0;
    @(posedge clk); #1;
    assert (iram_rdata === 32'h1234_5678) else $fatal(1, "IRAM[0] mismatch: %h", iram_rdata);
    assert (iram_rdata_b === 32'hDEAD_BEEF) else $fatal(1, "IRAM Port B mismatch: %h", iram_rdata_b);

    @(negedge clk);
    iram_addr = 13'd3;
    @(posedge clk); #1;
    assert (iram_rdata === 32'hDEAD_BEEF) else $fatal(1, "IRAM[3] mismatch: %h", iram_rdata);

    // Check en=0 holds previous rdata
    @(negedge clk);
    iram_en   = 1'b0;
    iram_addr = 13'd1;
    @(posedge clk); #1;
    assert (iram_rdata === 32'hDEAD_BEEF) else $fatal(1, "IRAM en=0 hold failed: %h", iram_rdata);

    // Check default NOP fill at uninitialized word
    @(negedge clk);
    iram_en   = 1'b1;
    iram_addr = 13'd100;
    @(posedge clk); #1;
    assert (iram_rdata === 32'h0000_0013) else $fatal(1, "IRAM NOP fill failed: %h", iram_rdata);

    // 2. Verify DRAM full-word write + 1-cycle read
    @(negedge clk);
    dram_en_a    = 1'b1;
    dram_we_a    = 4'b1111;
    dram_addr_a  = 14'd10;
    dram_wdata_a = 32'hAABB_CCDD;
    @(posedge clk); #1;

    // Read back word
    @(negedge clk);
    dram_we_a = 4'b0000;
    @(posedge clk); #1;
    assert (dram_rdata_a === 32'hAABB_CCDD) else $fatal(1, "DRAM word read mismatch: %h", dram_rdata_a);

    // 3. Verify DRAM byte-enable partial writes
    @(negedge clk);
    dram_we_a    = 4'b0010; // byte 1 only
    dram_wdata_a = 32'h0000_EE00;
    @(posedge clk); #1;

    @(negedge clk);
    dram_we_a    = 4'b1100; // upper halfword
    dram_wdata_a = 32'h1122_0000;
    @(posedge clk); #1;

    @(negedge clk);
    dram_we_a = 4'b0000;
    @(posedge clk); #1;
    assert (dram_rdata_a === 32'h1122_EEDD) else $fatal(1, "DRAM byte-write mismatch: %h", dram_rdata_a);

    // 4. Verify Dual-Port: Port B writes, Port A reads
    @(negedge clk);
    dram_en_a    = 1'b0;
    dram_en_b    = 1'b1;
    dram_we_b    = 4'b1111;
    dram_addr_b  = 14'd16383;
    dram_wdata_b = 32'hCAFE_BABE;
    @(posedge clk); #1;

    @(negedge clk);
    dram_en_b   = 1'b0;
    dram_we_b   = 4'b0000;
    dram_en_a   = 1'b1;
    dram_we_a   = 4'b0000;
    dram_addr_a = 14'd16383;
    @(posedge clk); #1;
    assert (dram_rdata_a === 32'hCAFE_BABE) else $fatal(1, "DRAM Port B->A mismatch: %h", dram_rdata_a);

    // 5. Verify Port A writes, Port B reads back
    @(negedge clk);
    dram_en_a    = 1'b1;
    dram_we_a    = 4'b1111;
    dram_addr_a  = 14'd42;
    dram_wdata_a = 32'h5A5A_F00D;
    @(posedge clk); #1;

    @(negedge clk);
    dram_en_a   = 1'b0;
    dram_we_a   = 4'b0000;
    dram_en_b   = 1'b1;
    dram_we_b   = 4'b0000;
    dram_addr_b = 14'd42;
    @(posedge clk); #1;
    assert (dram_rdata_b === 32'h5A5A_F00D) else $fatal(1, "DRAM Port A->B mismatch: %h", dram_rdata_b);

    $display("[PASS] bram_tb: IRAM (32KB) and Dual-Port DRAM (64KB) verified.");
    $finish;
  end

endmodule
