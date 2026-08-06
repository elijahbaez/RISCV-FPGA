// Unit Verification for Phase 4 Peripherals: spi_slave (2-FF CDC + DRAM Port B) & vga_ctrl + vram
`timescale 1ns/1ps

module spi_vga_unit_tb;

  logic clk_sys = 1'b0;
  initial forever #5 clk_sys = ~clk_sys; // 100 MHz

  logic clk_pix = 1'b0;
  initial forever #19.861 clk_pix = ~clk_pix; // ~25.175 MHz (async to 100 MHz)

  // -------------------------------------------------------------------------
  // Part A: spi_slave + dram Port B Verification
  // -------------------------------------------------------------------------
  logic        rst_sys;
  logic        spi_cs_n, spi_sclk, spi_mosi, spi_miso, spi_done_irq;
  logic        dram_en_b;
  logic [3:0]  dram_we_b;
  logic [13:0] dram_addr_b;
  logic [31:0] dram_wdata_b, dram_rdata_b;
  logic [31:0] dram_rdata_a;
  logic        cpu_done_set, cpu_done_clr;
  logic        spi_start_req, spi_mode_simd, spi_busy, spi_done;
  logic [7:0]  spi_rx_count;

  dram #(.DEPTH_WORDS(16384)) u_dram (
    .clk     (clk_sys),
    .en_a    (1'b0),
    .we_a    (4'b0000),
    .addr_a  (14'd0),
    .wdata_a (32'd0),
    .rdata_a (dram_rdata_a),
    .en_b    (dram_en_b),
    .we_b    (dram_we_b),
    .addr_b  (dram_addr_b),
    .wdata_b (dram_wdata_b),
    .rdata_b (dram_rdata_b)
  );

  spi_slave u_spi (
    .clk_sys       (clk_sys),
    .rst_sys       (rst_sys),
    .spi_cs_n      (spi_cs_n),
    .spi_sclk      (spi_sclk),
    .spi_mosi      (spi_mosi),
    .spi_miso      (spi_miso),
    .spi_done_irq  (spi_done_irq),
    .dram_en_b     (dram_en_b),
    .dram_we_b     (dram_we_b),
    .dram_addr_b   (dram_addr_b),
    .dram_wdata_b  (dram_wdata_b),
    .dram_rdata_b  (dram_rdata_b),
    .cpu_done_set  (cpu_done_set),
    .cpu_done_clr  (cpu_done_clr),
    .spi_start_req (spi_start_req),
    .spi_mode_simd (spi_mode_simd),
    .spi_busy      (spi_busy),
    .spi_done      (spi_done),
    .spi_rx_count  (spi_rx_count)
  );

  // Mode-0 async SPI Master BFM (~10.4 MHz SCLK = 48ns half period, async to 100MHz)
  task automatic spi_xfer_byte(input logic [7:0] tx, output logic [7:0] rx);
    rx = 8'h00;
    for (int b = 7; b >= 0; b--) begin
      spi_mosi = tx[b];
      #48;
      spi_sclk = 1'b1;
      #24;
      rx[b] = spi_miso;
      #24;
      spi_sclk = 1'b0;
    end
  endtask

  // -------------------------------------------------------------------------
  // Part B: vram + vga_ctrl Dual-Clock Verification
  // -------------------------------------------------------------------------
  logic        rst_pix;
  logic        vram_en_a, vga_vram_en;
  logic [3:0]  vram_we_a;
  logic [14:0] vram_addr_a, vga_vram_addr;
  logic [31:0] vram_wdata_a, vram_rdata_a, vga_vram_rdata;
  logic [3:0]  vga_r, vga_g, vga_b;
  logic        hsync, vsync;

  vram u_vram (
    .clk_a   (clk_sys),
    .en_a    (vram_en_a),
    .we_a    (vram_we_a),
    .addr_a  (vram_addr_a),
    .wdata_a (vram_wdata_a),
    .rdata_a (vram_rdata_a),
    .clk_b   (clk_pix),
    .en_b    (vga_vram_en),
    .addr_b  (vga_vram_addr),
    .rdata_b (vga_vram_rdata)
  );

  vga_ctrl u_vga (
    .clk_pix    (clk_pix),
    .rst_pix    (rst_pix),
    .vram_en    (vga_vram_en),
    .vram_addr  (vga_vram_addr),
    .vram_rdata (vga_vram_rdata),
    .vga_r      (vga_r),
    .vga_g      (vga_g),
    .vga_b      (vga_b),
    .hsync      (hsync),
    .vsync      (vsync)
  );

  logic [7:0] rx_b;
  logic [7:0] exp_bytes [8];

  initial begin
    rst_sys      = 1'b1;
    rst_pix      = 1'b1;
    spi_cs_n     = 1'b1;
    spi_sclk     = 1'b0;
    spi_mosi     = 1'b0;
    cpu_done_set = 1'b0;
    cpu_done_clr = 1'b0;

    vram_en_a    = 1'b0;
    vram_we_a    = 4'b0000;
    vram_addr_a  = 15'd0;
    vram_wdata_a = 32'd0;

    repeat (6) @(posedge clk_sys);
    @(negedge clk_sys);
    rst_sys = 1'b0;
    repeat (4) @(posedge clk_pix);
    @(negedge clk_pix);
    rst_pix = 1'b0;

    // 1. Write 8 bytes via SPI (0x01 WRITE_DRAM) at 0x0020 (word 8 & 9)
    exp_bytes = '{8'hDE, 8'hAD, 8'hBE, 8'hEF, 8'h11, 8'h22, 8'h33, 8'h44};
    spi_cs_n = 1'b0;
    #80;
    spi_xfer_byte(8'h01, rx_b);
    spi_xfer_byte(8'h00, rx_b);
    spi_xfer_byte(8'h20, rx_b);
    for (int i = 0; i < 8; i++) begin
      spi_xfer_byte(exp_bytes[i], rx_b);
    end
    #80;
    spi_cs_n = 1'b1;
    #120;

    assert (u_dram.mem[8] === 32'hEFBE_ADDE) else
      $fatal(1, "DRAM[8] mismatch: got %h", u_dram.mem[8]);
    assert (u_dram.mem[9] === 32'h4433_2211) else
      $fatal(1, "DRAM[9] mismatch: got %h", u_dram.mem[9]);
    assert (spi_rx_count === 8'd8) else
      $fatal(1, "Expected rx_count=8, got %0d", spi_rx_count);

    // 2. Read back 8 bytes via SPI (0x02 READ_DRAM + 1 turnaround dummy byte)
    spi_cs_n = 1'b0;
    #80;
    spi_xfer_byte(8'h02, rx_b);
    spi_xfer_byte(8'h00, rx_b);
    spi_xfer_byte(8'h20, rx_b);
    spi_xfer_byte(8'h00, rx_b); // Dummy turnaround byte
    for (int i = 0; i < 8; i++) begin
      spi_xfer_byte(8'h00, rx_b);
      assert (rx_b === exp_bytes[i]) else
        $fatal(1, "SPI READ_DRAM byte[%0d] expected %h, got %h", i, exp_bytes[i], rx_b);
    end
    #80;
    spi_cs_n = 1'b1;
    #100;

    // 3. Trigger WRITE_CTRL (0x03 -> start_req=1, mode_simd=1) & CPU ACK -> IRQ
    spi_cs_n = 1'b0;
    #80;
    spi_xfer_byte(8'h03, rx_b);
    spi_xfer_byte(8'h03, rx_b);
    #80;
    spi_cs_n = 1'b1;
    #100;

    assert (spi_start_req === 1'b1 && spi_mode_simd === 1'b1 && spi_done_irq === 1'b0) else
      $fatal(1, "SPI CTRL flags unexpected: req=%b simd=%b irq=%b",
             spi_start_req, spi_mode_simd, spi_done_irq);

    @(negedge clk_sys);
    cpu_done_set = 1'b1;
    @(negedge clk_sys);
    cpu_done_set = 1'b0;
    @(posedge clk_sys);
    #1;
    assert (spi_done_irq === 1'b1 && spi_start_req === 1'b0) else
      $fatal(1, "Expected spi_done_irq=1 and spi_start_req=0");

    // 4. Read status over SPI (0x04 + dummy -> status=0x01, rx_count=8, sig=0xA1)
    spi_cs_n = 1'b0;
    #80;
    spi_xfer_byte(8'h04, rx_b);
    spi_xfer_byte(8'h00, rx_b);
    spi_xfer_byte(8'h00, rx_b);
    assert (rx_b === 8'h0D) else $fatal(1, "Expected status 0x0D (cs_busy+done+simd), got %h", rx_b);
    spi_xfer_byte(8'h00, rx_b);
    assert (rx_b === 8'd8) else $fatal(1, "Expected rx_count 8, got %0d", rx_b);
    spi_xfer_byte(8'h00, rx_b);
    assert (rx_b === 8'hA1) else $fatal(1, "Expected ID 0xA1, got %h", rx_b);
    #80;
    spi_cs_n = 1'b1;

    // 5. Write VRAM Bank 0 (y=0 word 0 & word 1 boundary x=15/16) and Bank 1 (y=410)
    @(negedge clk_sys);
    vram_en_a    = 1'b1;
    vram_we_a    = 4'b1111;
    vram_addr_a  = 15'd0;              // Bank 0 word 0: px0=01, px1=10, px2=11, px15=00
    vram_wdata_a = 32'h0000_0039;      // bits[5:0] = {11, 10, 01}
    @(negedge clk_sys);
    vram_addr_a  = 15'd1;              // Bank 0 word 1: px16=10, px31=01 (must NOT bleed to px15!)
    vram_wdata_a = 32'h4000_0002;
    @(negedge clk_sys);
    vram_addr_a  = 15'd16400;          // Bank 1 (y=410, x=0): px0 = 2'b11
    vram_wdata_a = 32'h0000_0003;
    @(negedge clk_sys);
    vram_en_a    = 1'b0;
    vram_we_a    = 4'b0000;

    // Wait for frame wrap and check 1 complete VGA frame (800 x 525 clk_pix)
    begin
      int hsync_low = 0, vsync_low = 0;
      bit saw_bank0_white = 0, saw_bank0_amber = 0, saw_bank0_simd = 0, saw_bank1_simd = 0;

      // Sync to start of next Vsync active pulse then count 1 full frame
      @(negedge vsync);
      @(posedge vsync);
      for (int c = 0; c < 800 * 525; c++) begin
        @(posedge clk_pix);
        #1;
        if (!hsync) hsync_low++;
        if (!vsync) vsync_low++;
        if ({vga_r, vga_g, vga_b} === 12'hEEE) saw_bank0_white = 1'b1;
        if ({vga_r, vga_g, vga_b} === 12'hFA1) saw_bank0_amber = 1'b1;
        if ({vga_r, vga_g, vga_b} === 12'h2E9 && u_vga.v_cnt_q < 10) saw_bank0_simd = 1'b1;
        if ({vga_r, vga_g, vga_b} === 12'h2E9 && u_vga.v_cnt_q >= 409) saw_bank1_simd = 1'b1;
        // Verify x=15 (2-cycle output latency -> h_cnt_q==17 on y==0) is Navy BG (#012), not word1 px31 (#EEE)
        if (u_vga.v_cnt_q == 0 && u_vga.h_cnt_q == 17) begin
          assert ({vga_r, vga_g, vga_b} === 12'h012) else
            $fatal(1, "VGA 16px word boundary bleed at x=15: got %h%h%h", vga_r, vga_g, vga_b);
        end
        if (u_vga.v_cnt_q == 0 && u_vga.h_cnt_q == 18) begin
          assert ({vga_r, vga_g, vga_b} === 12'hFA1) else
            $fatal(1, "VGA x=16 mismatch: expected #FA1, got %h%h%h", vga_r, vga_g, vga_b);
        end
      end

      assert (hsync_low == 96 * 525) else
        $fatal(1, "Hsync low count mismatch: %0d != %0d", hsync_low, 96 * 525);
      assert (vsync_low == 2 * 800) else
        $fatal(1, "Vsync low count mismatch: %0d != %0d", vsync_low, 2 * 800);
      assert (saw_bank0_white && saw_bank0_amber && saw_bank0_simd && saw_bank1_simd) else
        $fatal(1, "Missing VGA palette outputs (w=%b a=%b s0=%b s1=%b)",
               saw_bank0_white, saw_bank0_amber, saw_bank0_simd, saw_bank1_simd);
    end

    $display("[PASS] spi_vga_unit_tb: Mode-0 SPI CDC + DRAM Port B + 76.8KB VRAM + 640x480@60Hz VGA verified!");
    $finish;
  end

  logic _unused_tb;
  assign _unused_tb = &{1'b0, dram_rdata_a, vram_rdata_a, spi_busy, spi_done};

endmodule
