// Clock Generator: 100 MHz System Clock + 25.175 MHz VGA Pixel Clock
// Uses Artix-7 MMCME2_BASE (FVCO = 900 MHz -> 100.000 MHz & 25.1748 MHz) in Vivado,
// and an independent behavioral 25.175 MHz oscillator in Verilator simulation.
`timescale 1ns/1ps

module clk_gen (
  input  logic clk_in_100m,
  output logic clk_sys,
  output logic clk_pix,
  output logic locked
);

`ifdef VERILATOR
  assign clk_sys = clk_in_100m;

  logic [1:0] pix_div_q = 2'd0;
  always_ff @(posedge clk_in_100m) begin
    pix_div_q <= pix_div_q + 2'd1; // 25 MHz pixel clock model for Verilator
  end
  assign clk_pix = pix_div_q[1];

  logic [2:0] lock_cnt_q = 3'd0;
  always_ff @(posedge clk_in_100m) begin
    if (lock_cnt_q != 3'd7) begin
      lock_cnt_q <= lock_cnt_q + 3'd1;
    end
  end
  assign locked = (lock_cnt_q == 3'd7);
`else
  logic clkfb_raw, clkfb_buf;
  logic clk_pix_raw, clk_sys_raw;

  MMCME2_BASE #(
    .BANDWIDTH          ("OPTIMIZED"),
    .CLKFBOUT_MULT_F    (9.000),   // 100 MHz * 9 = 900 MHz VCO
    .CLKFBOUT_PHASE     (0.0),
    .CLKIN1_PERIOD      (10.000),
    .CLKOUT0_DIVIDE_F   (35.750),  // 900 / 35.75 = 25.174825 MHz VGA pixel clock
    .CLKOUT1_DIVIDE     (9),       // 900 / 9     = 100.000 MHz system clock
    .CLKOUT0_DUTY_CYCLE (0.5),
    .CLKOUT1_DUTY_CYCLE (0.5),
    .CLKOUT0_PHASE      (0.0),
    .CLKOUT1_PHASE      (0.0),
    .DIVCLK_DIVIDE      (1),
    .REF_JITTER1        (0.010),
    .STARTUP_WAIT       ("FALSE")
  ) u_mmcm (
    .CLKIN1   (clk_in_100m),
    .CLKFBIN  (clkfb_buf),
    .CLKFBOUT (clkfb_raw),
    .CLKOUT0  (clk_pix_raw),
    .CLKOUT1  (clk_sys_raw),
    .CLKOUT2  (),
    .CLKOUT3  (),
    .CLKOUT4  (),
    .CLKOUT5  (),
    .CLKOUT6  (),
    .CLKFBOUTB(),
    .CLKOUT0B (),
    .CLKOUT1B (),
    .CLKOUT2B (),
    .CLKOUT3B (),
    .LOCKED   (locked),
    .PWRDWN   (1'b0),
    .RST      (1'b0)
  );

  BUFG u_bufg_fb  (.I(clkfb_raw),   .O(clkfb_buf));
  BUFG u_bufg_sys (.I(clk_sys_raw), .O(clk_sys));
  BUFG u_bufg_pix (.I(clk_pix_raw), .O(clk_pix));
`endif

endmodule
