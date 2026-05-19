// System-level simulation of basys3_top running compiled RV32I bare-metal firmware
`timescale 1ns/1ps
module basys3_top_tb;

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
    .IRAM_INIT_FILE   ("fw/phase1_bringup.hex"),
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

  logic _unused_p4;
  assign _unused_p4 = &{1'b0, spi_miso, spi_done_irq, vgaRed, vgaGreen, vgaBlue, Hsync, Vsync};

  // Decode active-low 7-segment pattern back to nibble for verification
  function automatic logic [3:0] decode_seg(input logic [6:0] s);
    case (s)
      7'b100_0000: return 4'h0;
      7'b111_1001: return 4'h1;
      7'b010_0100: return 4'h2;
      7'b011_0000: return 4'h3;
      7'b001_1001: return 4'h4;
      7'b001_0010: return 4'h5;
      7'b000_0010: return 4'h6;
      7'b111_1000: return 4'h7;
      7'b000_0000: return 4'h8;
      7'b001_0000: return 4'h9;
      7'b000_1000: return 4'hA;
      7'b000_0011: return 4'hB;
      7'b100_0110: return 4'hC;
      7'b010_0001: return 4'hD;
      7'b000_0110: return 4'hE;
      7'b000_1110: return 4'hF;
      default:     return 4'h0;
    endcase
  endfunction

  task automatic check_7seg(input logic [15:0] expected);
    logic [3:0] seen_digits;
    logic [15:0] captured;
    seen_digits = 4'b0000;
    captured    = 16'h0000;
    repeat (40) begin
      @(posedge clk);
      #1;
      assert (dp === 1'b1) else $fatal(1, "Expected dp off (1'b1)");
      case (an)
        4'b1110: begin captured[3:0]   = decode_seg(seg); seen_digits[0] = 1'b1; end
        4'b1101: begin captured[7:4]   = decode_seg(seg); seen_digits[1] = 1'b1; end
        4'b1011: begin captured[11:8]  = decode_seg(seg); seen_digits[2] = 1'b1; end
        4'b0111: begin captured[15:12] = decode_seg(seg); seen_digits[3] = 1'b1; end
        default: $fatal(1, "Invalid 7-seg anode pattern: %b", an);
      endcase
    end
    assert (seen_digits === 4'b1111) else $fatal(1, "Not all 4 digits scanned: %b", seen_digits);
    assert (captured === expected) else
      $fatal(1, "7-seg mismatch: got 0x%04h, expected 0x%04h", captured, expected);
  endtask

  initial begin
    // 1. Power-on reset + SW14=1 -> DRAM BRAM self-test pass code (0xACE1)
    btnC = 1'b1;
    sw   = 16'h4000;
    repeat (12) @(posedge clk);
    @(negedge clk);
    btnC = 1'b0;

    // Wait for firmware boot + DRAM test + MMIO write (at 50 MHz cpu_clk = clk/2)
    repeat (350) @(posedge clk);
    assert (led === 16'h4001) else $fatal(1, "DRAM self-test LED mismatch: %h", led);
    check_7seg(16'hACE1);

    // 2. Switch to SW15=1 echo mode -> SW = 0x80CA
    @(negedge clk);
    sw = 16'h80CA;
    repeat (250) @(posedge clk);
    assert (led === 16'h80CA) else $fatal(1, "Echo LED mismatch: %h", led);
    check_7seg(16'h80CA);

    $display("[PASS] basys3_top_tb: Boot, DRAM self-test (0xACE1), LEDs, SW sync, and 7-seg mux verified.");
    $finish;
  end

endmodule
