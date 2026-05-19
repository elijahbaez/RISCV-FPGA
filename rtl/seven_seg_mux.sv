// 4-Digit Common-Anode 7-Segment Multiplexer for Digilent Basys 3
// Active-low anodes (an[3:0]) and active-low segments (seg[6:0] = {CG..CA})
`timescale 1ns/1ps

module seven_seg_mux #(
  parameter int REFRESH_BITS = 18  // 100 MHz / 2^16 ~ 1.52 kHz digit scan (250 Hz/digit)
) (
  input  logic        clk,
  input  logic        rst,
  input  logic [15:0] hex_val,
  output logic [6:0]  seg,
  output logic        dp,
  output logic [3:0]  an
);

  logic [REFRESH_BITS-1:0] div_cnt;
  logic [1:0]              digit_sel;
  logic [3:0]              nibble;

  always_ff @(posedge clk) begin
    if (rst) begin
      div_cnt <= '0;
    end else begin
      div_cnt <= div_cnt + 1'b1;
    end
  end

  assign digit_sel = div_cnt[REFRESH_BITS-1 -: 2];
  assign dp        = 1'b1; // Decimal point off (active-low)

  always_comb begin
    case (digit_sel)
      2'd0: begin an = 4'b1110; nibble = hex_val[3:0];   end
      2'd1: begin an = 4'b1101; nibble = hex_val[7:4];   end
      2'd2: begin an = 4'b1011; nibble = hex_val[11:8];  end
      2'd3: begin an = 4'b0111; nibble = hex_val[15:12]; end
    endcase
  end

  // seg = {CG, CF, CE, CD, CC, CB, CA} (active-low)
  always_comb begin
    case (nibble)
      4'h0: seg = 7'b100_0000;
      4'h1: seg = 7'b111_1001;
      4'h2: seg = 7'b010_0100;
      4'h3: seg = 7'b011_0000;
      4'h4: seg = 7'b001_1001;
      4'h5: seg = 7'b001_0010;
      4'h6: seg = 7'b000_0010;
      4'h7: seg = 7'b111_1000;
      4'h8: seg = 7'b000_0000;
      4'h9: seg = 7'b001_0000;
      4'hA: seg = 7'b000_1000;
      4'hB: seg = 7'b000_0011;
      4'hC: seg = 7'b100_0110;
      4'hD: seg = 7'b010_0001;
      4'hE: seg = 7'b000_0110;
      4'hF: seg = 7'b000_1110;
    endcase
  end

endmodule
