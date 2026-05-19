// VGA Controller (640x480 @ 60 Hz, 25.175 MHz pixel clock)
// Reads 2-bit-per-pixel framebuffer from dual-clock VRAM Port B (16 pixels per 32-bit word,
// 40 words per 640-pixel line) and outputs registered RGB444 + Hsync/Vsync.
`timescale 1ns/1ps

module vga_ctrl (
  input  logic        clk_pix,
  input  logic        rst_pix,

  // VRAM Port B Read Interface (1-cycle synchronous read latency)
  output logic        vram_en,
  output logic [14:0] vram_addr,
  input  logic [31:0] vram_rdata,

  // VGA Pins (Basys 3 RGB444 + active-low Sync)
  output logic [3:0]  vga_r,
  output logic [3:0]  vga_g,
  output logic [3:0]  vga_b,
  output logic        hsync,
  output logic        vsync
);

  // VESA 640x480 @ 60 Hz Timing (800 x 525 total @ 25.175 MHz)
  localparam int H_VIS   = 640;
  localparam int H_FP    = 16;
  localparam int H_SYNC  = 96;
  localparam int H_BP    = 48;
  localparam int H_TOTAL = H_VIS + H_FP + H_SYNC + H_BP; // 800

  localparam int V_VIS   = 480;
  localparam int V_FP    = 10;
  localparam int V_SYNC  = 2;
  localparam int V_BP    = 33;
  localparam int V_TOTAL = V_VIS + V_FP + V_SYNC + V_BP; // 525

  logic [9:0] h_cnt_q, v_cnt_q;
  logic [9:0] h_next, v_next;

  always_comb begin
    if (h_cnt_q == 10'(H_TOTAL - 1)) begin
      h_next = 10'd0;
      v_next = (v_cnt_q == 10'(V_TOTAL - 1)) ? 10'd0 : (v_cnt_q + 10'd1);
    end else begin
      h_next = h_cnt_q + 10'd1;
      v_next = v_cnt_q;
    end
  end

  always_ff @(posedge clk_pix) begin
    if (rst_pix) begin
      h_cnt_q <= 10'd0;
      v_cnt_q <= 10'd0;
    end else begin
      h_cnt_q <= h_next;
      v_cnt_q <= v_next;
    end
  end

  // Issue VRAM read for (h_next, v_next) so vram_rdata aligns with pipeline stage 1
  wire next_visible = (h_next < 10'(H_VIS)) && (v_next < 10'(V_VIS));
  wire [14:0] y_mul_40 = ({5'd0, v_next} << 5) + ({5'd0, v_next} << 3); // v_next * 40
  assign vram_en   = next_visible;
  assign vram_addr = y_mul_40 + {9'd0, h_next[9:4]}; // 16 pixels per 32-bit word

  // Stage 1: Delay sync/blank/subpixel index by 1 clk_pix to align with BRAM read
  logic       de_d1_q, hsync_d1_q, vsync_d1_q;
  logic [3:0] pix_sel_d1_q;

  always_ff @(posedge clk_pix) begin
    if (rst_pix) begin
      de_d1_q      <= 1'b0;
      hsync_d1_q   <= 1'b1;
      vsync_d1_q   <= 1'b1;
      pix_sel_d1_q <= 4'd0;
    end else begin
      de_d1_q      <= (h_cnt_q < 10'(H_VIS)) && (v_cnt_q < 10'(V_VIS));
      hsync_d1_q   <= !((h_cnt_q >= 10'(H_VIS + H_FP)) &&
                        (h_cnt_q <  10'(H_VIS + H_FP + H_SYNC)));
      vsync_d1_q   <= !((v_cnt_q >= 10'(V_VIS + V_FP)) &&
                        (v_cnt_q <  10'(V_VIS + V_FP + V_SYNC)));
      pix_sel_d1_q <= h_cnt_q[3:0];
    end
  end

  // Extract 2-bit pixel from 32-bit VRAM word (little-endian: pixel 0 at bits [1:0])
  logic [1:0] pix_code;
  assign pix_code = vram_rdata[({1'b0, pix_sel_d1_q} << 1) +: 2];

  // 4-Color RGB444 Telemetry Palette:
  //   00 = Deep Slate Navy (#012) Background
  //   01 = Crisp White     (#EEE) Text, Borders & Labels
  //   10 = Amber           (#FA1) Scalar RV32IM Metric Bar
  //   11 = Emerald Cyan    (#2E9) Custom mac4.s8 SIMD Metric Bar
  logic [3:0] pal_r, pal_g, pal_b;
  always_comb begin
    if (!de_d1_q) begin
      pal_r = 4'h0;
      pal_g = 4'h0;
      pal_b = 4'h0;
    end else begin
      case (pix_code)
        2'b00: begin pal_r = 4'h0; pal_g = 4'h1; pal_b = 4'h2; end
        2'b01: begin pal_r = 4'hE; pal_g = 4'hE; pal_b = 4'hE; end
        2'b10: begin pal_r = 4'hF; pal_g = 4'hA; pal_b = 4'h1; end
        2'b11: begin pal_r = 4'h2; pal_g = 4'hE; pal_b = 4'h9; end
      endcase
    end
  end

  // Stage 2: Glitch-free registered VGA output pins
  always_ff @(posedge clk_pix) begin
    if (rst_pix) begin
      vga_r <= 4'h0;
      vga_g <= 4'h0;
      vga_b <= 4'h0;
      hsync <= 1'b1;
      vsync <= 1'b1;
    end else begin
      vga_r <= pal_r;
      vga_g <= pal_g;
      vga_b <= pal_b;
      hsync <= hsync_d1_q;
      vsync <= vsync_d1_q;
    end
  end

endmodule
