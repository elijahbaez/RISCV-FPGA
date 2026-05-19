// End-to-End Phase 4 SoC Co-Simulation: RV32IM+mac4.s8 Core + SPI Host Offload + VGA Telemetry
`timescale 1ns/1ps

module phase4_soc_tb;

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  logic        btnC;
  logic [15:0] sw, led;
  logic [6:0]  seg;
  logic        dp;
  logic [3:0]  an;

  logic        spi_cs_n, spi_sclk, spi_mosi, spi_miso, spi_done_irq;
  logic [3:0]  vgaRed, vgaGreen, vgaBlue;
  logic        Hsync, Vsync;

  basys3_top #(
    .IRAM_INIT_FILE   ("fw/phase4_soc_fw.hex"),
    .SEG_REFRESH_BITS (4)
  ) dut (
    .clk          (clk),
    .btnC         (btnC),
    .sw           (sw),
    .led          (led),
    .seg          (seg),
    .dp           (dp),
    .an           (an),
    .spi_cs_n     (spi_cs_n),
    .spi_sclk     (spi_sclk),
    .spi_mosi     (spi_mosi),
    .spi_miso     (spi_miso),
    .spi_done_irq (spi_done_irq),
    .vgaRed       (vgaRed),
    .vgaGreen     (vgaGreen),
    .vgaBlue      (vgaBlue),
    .Hsync        (Hsync),
    .Vsync        (Vsync)
  );

  logic [7:0]  rx_b;
  logic [7:0]  read_buf [48];
  int signed   host_vec [64];

  logic _unused_pins;
  assign _unused_pins = &{1'b0, rx_b, seg, dp, an, vgaRed, vgaGreen, vgaBlue, Hsync, Vsync};

  // Virtual ESP32-S3 Mode-0 SPI Master BFM (~10 MHz async)
  task automatic spi_byte(input logic [7:0] tx, output logic [7:0] rx);
    rx = 8'h00;
    for (int b = 7; b >= 0; b--) begin
      spi_mosi = tx[b];
      #50;
      spi_sclk = 1'b1;
      #25;
      rx[b] = spi_miso;
      #25;
      spi_sclk = 1'b0;
    end
  endtask

  int cyc = 0;

  initial begin
    btnC     = 1'b1;
    sw       = 16'h0001; // SW0=1
    spi_cs_n = 1'b1;
    spi_sclk = 1'b0;
    spi_mosi = 1'b0;

    repeat (6) @(posedge clk);
    @(negedge clk);
    btnC = 1'b0;

    // 1. Wait for boot benchmark + initial VGA dashboard paint ("VGA1" = 0x56474131)
    while (dut.u_dram.mem[12] !== 32'h5647_4131 && cyc < 500000) begin
      @(posedge clk);
      cyc++;
    end
    assert (dut.u_dram.mem[12] === 32'h5647_4131) else
      $fatal(1, "Timeout waiting for Phase 4 boot & VGA init (cyc=%0d)", cyc);
    assert (dut.u_dram.mem[10] === 32'h600D_A144 && dut.u_dram.mem[5] === 32'd1) else
      $fatal(1, "Boot benchmark parity failure");

    $display("[INFO] Boot Scalar=%0d cyc, SIMD=%0d cyc, VGA Frame Init complete @ %0d cyc",
             dut.u_dram.mem[0], dut.u_dram.mem[1], cyc);

    // Check VGA VRAM has non-zero bars rendered in Bank 0 (Scalar bar row 110, word 4402)
    assert (dut.u_vram.mem_lo[4402] === 32'hAAAA_AAAA) else
      $fatal(1, "Expected Amber Scalar bar pixels in VRAM, got %h", dut.u_vram.mem_lo[4402]);
    assert (dut.u_vram.mem_lo[8402] === 32'hFFFF_FFFF) else
      $fatal(1, "Expected Cyan SIMD bar pixels in VRAM, got %h", dut.u_vram.mem_lo[8402]);

    // 2. Host ESP32-S3 streams a new 64-byte INT8 vector (pattern favoring non-default class)
    for (int i = 0; i < 64; i++) begin
      host_vec[i] = ((i * 5) % 41) - 20;
    end

    spi_cs_n = 1'b0;
    #80;
    spi_xfer_hdr: begin
      spi_byte(8'h01, rx_b); // CMD_WRITE_DRAM
      spi_byte(8'h01, rx_b); // addr = 0x0100 (SPI_IN_BUF)
      spi_byte(8'h00, rx_b);
      for (int i = 0; i < 64; i++) begin
        spi_byte(host_vec[i][7:0], rx_b);
      end
    end
    #80;
    spi_cs_n = 1'b1;
    #120;

    // 3. Trigger SIMD inference via SPI WRITE_CTRL (0x03, 0x03)
    spi_cs_n = 1'b0;
    #80;
    spi_byte(8'h03, rx_b);
    spi_byte(8'h03, rx_b); // bit0=start_req, bit1=mode_simd
    #80;
    spi_cs_n = 1'b1;

    // 4. Wait for DONE IRQ output (JA4)
    begin
      int wait_c = 0;
      while (!spi_done_irq && wait_c < 200000) begin
        @(posedge clk);
        wait_c++;
      end
      assert (spi_done_irq === 1'b1) else
        $fatal(1, "Timeout waiting for spi_done_irq after SPI start trigger");
      $display("[INFO] SPI Host inference completed -> spi_done_irq asserted in %0d cycles!", wait_c);
    end

    // 5. Read back results from DRAM[0x0000..0x002F] over SPI READ_DRAM (0x02)
    spi_cs_n = 1'b0;
    #80;
    spi_byte(8'h02, rx_b);
    spi_byte(8'h00, rx_b);
    spi_byte(8'h00, rx_b);
    spi_byte(8'h00, rx_b); // dummy turnaround
    for (int i = 0; i < 48; i++) begin
      spi_byte(8'h00, read_buf[i]);
    end
    #80;
    spi_cs_n = 1'b1;

    begin
      logic [31:0] spi_simd_cyc, spi_pred, spi_magic, spi_cnt;
      int signed s0, s1, s2, s3;
      spi_simd_cyc = {read_buf[7],  read_buf[6],  read_buf[5],  read_buf[4]};
      spi_pred     = {read_buf[19], read_buf[18], read_buf[17], read_buf[16]};
      s0 = $signed({read_buf[27], read_buf[26], read_buf[25], read_buf[24]});
      s1 = $signed({read_buf[31], read_buf[30], read_buf[29], read_buf[28]});
      s2 = $signed({read_buf[35], read_buf[34], read_buf[33], read_buf[32]});
      s3 = $signed({read_buf[39], read_buf[38], read_buf[37], read_buf[36]});
      spi_magic    = {read_buf[43], read_buf[42], read_buf[41], read_buf[40]};
      spi_cnt      = {read_buf[47], read_buf[46], read_buf[45], read_buf[44]};

      assert (spi_magic === 32'h600D_A144) else
        $fatal(1, "SPI readback magic mismatch: %h", spi_magic);
      assert (spi_cnt === 32'd1) else
        $fatal(1, "Expected host_infers=1, got %0d", spi_cnt);
      assert (led[2] === 1'b1 && led[0] === 1'b1) else
        $fatal(1, "Expected LED[2](spi_done) & LED[0](simd) high, got %h", led);

      $display("[INFO] SPI Readback: simd_cyc=%0d pred=%0d scores=[%0d, %0d, %0d, %0d] infers=%0d",
               spi_simd_cyc, spi_pred, s0, s1, s2, s3, spi_cnt);
    end

    $display("[PASS] phase4_soc_tb: Full SPI DMA Offload + IRQ + VGA Telemetry SoC verified!");
    $finish;
  end

endmodule
