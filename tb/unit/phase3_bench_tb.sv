// Phase 3 Benchmark Verification Testbench (Basys 3 SoC running INT8 MLP Scalar vs mac4.s8 SIMD)
`timescale 1ns/1ps
module phase3_bench_tb;

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  logic        btnC;
  logic [15:0] sw;
  logic [15:0] led;
  logic [6:0]  seg;
  logic        dp;
  logic [3:0]  an;
  logic        spi_miso, spi_done_irq;
  logic [3:0]  vgaRed, vgaGreen, vgaBlue;
  logic        Hsync, Vsync;

  basys3_top #(
    .IRAM_INIT_FILE   ("fw/phase3_ai_bench.hex"),
    .SEG_REFRESH_BITS (4)
  ) dut (
    .clk          (clk),
    .btnC         (btnC),
    .sw           (sw),
    .led          (led),
    .seg          (seg),
    .dp           (dp),
    .an           (an),
    .spi_cs_n     (1'b1),
    .spi_sclk     (1'b0),
    .spi_mosi     (1'b0),
    .spi_miso     (spi_miso),
    .spi_done_irq (spi_done_irq),
    .vgaRed       (vgaRed),
    .vgaGreen     (vgaGreen),
    .vgaBlue      (vgaBlue),
    .Hsync        (Hsync),
    .Vsync        (Vsync)
  );

  logic _unused_seg;
  assign _unused_seg = &{1'b0, led[11:2], seg, dp, an,
                         spi_miso, spi_done_irq, vgaRed, vgaGreen, vgaBlue, Hsync, Vsync};

  int cyc = 0;

  initial begin
    btnC = 1'b1;
    sw   = 16'h0001; // Start with SW0=1 (SIMD mode) after boot measurement
    repeat (6) @(posedge clk);
    @(negedge clk);
    btnC = 1'b0;

    // Wait for boot benchmark (scalar + simd parity & cycle counts) to write 0x600DA133
    while (dut.u_dram.mem[10] !== 32'h600D_A133 && cyc < 50000) begin
      @(posedge clk);
      cyc++;
    end

    assert (dut.u_dram.mem[10] === 32'h600D_A133) else
      $fatal(1, "Timeout waiting for Phase 3 benchmark completion");

    begin
      int unsigned scalar_cyc, simd_cyc, scalar_ins, simd_ins, pred_cls, match_ok;
      real speedup;
      scalar_cyc = dut.u_dram.mem[0];
      simd_cyc   = dut.u_dram.mem[1];
      scalar_ins = dut.u_dram.mem[2];
      simd_ins   = dut.u_dram.mem[3];
      pred_cls   = dut.u_dram.mem[4];
      match_ok   = dut.u_dram.mem[5];
      speedup    = real'(scalar_cyc) / real'(simd_cyc);

      $display("[INFO] Scalar RV32IM : %0d cycles, %0d instret", scalar_cyc, scalar_ins);
      $display("[INFO] Custom mac4.s8: %0d cycles, %0d instret", simd_cyc, simd_ins);
      $display("[INFO] Speedup       : %.2fx (class=%0d, scores=[%0d, %0d, %0d, %0d])",
               speedup, pred_cls,
               $signed(dut.u_dram.mem[6]), $signed(dut.u_dram.mem[7]),
               $signed(dut.u_dram.mem[8]), $signed(dut.u_dram.mem[9]));

      assert (match_ok === 1) else $fatal(1, "Scalar vs SIMD numerical mismatch!");
      assert (speedup >= 3.5) else $fatal(1, "Expected >=3.5x speedup, got %.2fx", speedup);
    end

    // Verify SW0=1 SIMD LED indication + one-hot predicted class on led[15:12]
    repeat (3000) @(posedge clk);
    assert (led[1:0] === 2'b11) else $fatal(1, "Expected LED[1:0]=2'b11 in SIMD mode, got %b", led[1:0]);
    assert (led[15:12] === (4'b0001 << dut.u_dram.mem[4][1:0])) else
      $fatal(1, "Expected one-hot class LED, got %b", led[15:12]);

    // Toggle SW0=0 -> Scalar mode
    @(negedge clk);
    sw = 16'h0000;
    repeat (15000) @(posedge clk);
    assert (led[1:0] === 2'b10) else $fatal(1, "Expected LED[1:0]=2'b10 in Scalar mode, got %b", led[1:0]);

    $display("[PASS] phase3_bench_tb: INT8 MLP Scalar vs mac4.s8 SIMD parity and speedup verified!");
    $finish;
  end

endmodule
