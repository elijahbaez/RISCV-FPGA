// 4-way packed signed INT8 Multiply-Accumulate (mac4.s8) on Artix-7 DSP48E1 slices
// Computes: result = acc_in + (a0*b0 + a1*b1 + a2*b2 + a3*b3)
// Uses 1 internal DSP48E1 MREG pipeline stage (1 stall cycle, 2 EX cycles total)
// to close 100 MHz timing cleanly on Artix-7 (-1) with comfortable slack.
`timescale 1ns/1ps

module mac4_unit (
  input  logic        clk,
  input  logic        rst,
  input  logic        start,
  input  logic [31:0] op_a,
  input  logic [31:0] op_b,
  input  logic [31:0] acc_in,
  output logic        stall,
  output logic        done,
  output logic [31:0] result
);

  logic signed [7:0] a0, a1, a2, a3;
  logic signed [7:0] b0, b1, b2, b3;

  assign a0 = $signed(op_a[7:0]);
  assign a1 = $signed(op_a[15:8]);
  assign a2 = $signed(op_a[23:16]);
  assign a3 = $signed(op_a[31:24]);

  assign b0 = $signed(op_b[7:0]);
  assign b1 = $signed(op_b[15:8]);
  assign b2 = $signed(op_b[23:16]);
  assign b3 = $signed(op_b[31:24]);

  (* use_dsp = "yes" *) logic signed [15:0] p0_q, p1_q, p2_q, p3_q;
  logic [31:0] acc_q;
  logic        done_q;

  always_ff @(posedge clk) begin
    if (rst) begin
      p0_q   <= 16'sd0;
      p1_q   <= 16'sd0;
      p2_q   <= 16'sd0;
      p3_q   <= 16'sd0;
      acc_q  <= 32'd0;
      done_q <= 1'b0;
    end else if (start && !done_q) begin
      p0_q   <= a0 * b0;
      p1_q   <= a1 * b1;
      p2_q   <= a2 * b2;
      p3_q   <= a3 * b3;
      acc_q  <= acc_in;
      done_q <= 1'b1;
    end else begin
      done_q <= 1'b0;
    end
  end

  (* use_dsp = "no" *) logic signed [16:0] sum01, sum23;
  (* use_dsp = "no" *) logic signed [17:0] sum_all;
  (* use_dsp = "no" *) logic [31:0]        acc_sum;

  assign sum01   = $signed({p0_q[15], p0_q}) + $signed({p1_q[15], p1_q});
  assign sum23   = $signed({p2_q[15], p2_q}) + $signed({p3_q[15], p3_q});
  assign sum_all = $signed({sum01[16], sum01}) + $signed({sum23[16], sum23});
  assign acc_sum = acc_q + {{14{sum_all[17]}}, sum_all};

  assign done   = done_q;
  assign stall  = start && !done_q;
  assign result = acc_sum;

endmodule
