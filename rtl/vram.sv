// Dual-Clock True Dual-Port 76.8 KB Video Framebuffer BRAM (640x480 @ 2bpp = 19,200 x 32-bit)
// Port A: 100 MHz CPU byte/word writes (0x3000_0000 .. 0x3001_2BFF)
// Port B: 25.175 MHz VGA pixel scanout read-only
// Banked as 16384x32 (16 RAMB36E1) + 4096x32 (4 RAMB36E1) = 20 RAMB36E1 total on Artix-7.
`timescale 1ns/1ps

module vram (
  // Port A (System clock domain - CPU)
  input  logic        clk_a,
  input  logic        en_a,
  input  logic [3:0]  we_a,
  input  logic [14:0] addr_a, // 0 .. 19199 word index
  input  logic [31:0] wdata_a,
  output logic [31:0] rdata_a,

  // Port B (Pixel clock domain - VGA controller)
  input  logic        clk_b,
  input  logic        en_b,
  input  logic [14:0] addr_b,
  output logic [31:0] rdata_b
);

  (* ram_style = "block" *)
  logic [31:0] mem_lo [0:16383];

  (* ram_style = "block" *)
  logic [31:0] mem_hi [0:4095];

  initial begin
    for (int i = 0; i < 16384; i++) begin
      mem_lo[i] = 32'h0000_0000;
    end
    for (int j = 0; j < 4096; j++) begin
      mem_hi[j] = 32'h0000_0000;
    end
  end

  logic        bank_sel_a_q;
  logic [31:0] rdata_lo_a_q, rdata_hi_a_q;

  always_ff @(posedge clk_a) begin
    if (en_a) begin
      bank_sel_a_q <= addr_a[14];
      if (!addr_a[14]) begin
        for (int i = 0; i < 4; i++) begin
          if (we_a[i]) begin
            mem_lo[addr_a[13:0]][i*8 +: 8] <= wdata_a[i*8 +: 8];
          end
        end
        rdata_lo_a_q <= mem_lo[addr_a[13:0]];
      end else begin
        for (int i = 0; i < 4; i++) begin
          if (we_a[i]) begin
            mem_hi[addr_a[11:0]][i*8 +: 8] <= wdata_a[i*8 +: 8];
          end
        end
        rdata_hi_a_q <= mem_hi[addr_a[11:0]];
      end
    end
  end

  assign rdata_a = bank_sel_a_q ? rdata_hi_a_q : rdata_lo_a_q;

  logic        bank_sel_b_q;
  logic [31:0] rdata_lo_b_q, rdata_hi_b_q;

  always_ff @(posedge clk_b) begin
    if (en_b) begin
      bank_sel_b_q <= addr_b[14];
      if (!addr_b[14]) begin
        rdata_lo_b_q <= mem_lo[addr_b[13:0]];
      end else begin
        rdata_hi_b_q <= mem_hi[addr_b[11:0]];
      end
    end
  end

  assign rdata_b = bank_sel_b_q ? rdata_hi_b_q : rdata_lo_b_q;

  logic _unused_addr;
  assign _unused_addr = &{1'b0, addr_a[13:12], addr_b[13:12]};

endmodule
