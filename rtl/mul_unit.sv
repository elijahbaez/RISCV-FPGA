// RV32M Hardware Multiplier (DSP48E1 pipelined) & Iterative Divider
// - MUL/MULH/MULHSU/MULHU: 2-cycle stall (3 EX cycles total), inferred on DSP48E1
// - DIV/DIVU/REM/REMU: 32-cycle iterative restoring divider (1 cycle on div-by-zero/overflow)
`timescale 1ns/1ps

module mul_unit
  import rv32_pkg::*;
(
  input  logic        clk,
  input  logic        rst,
  input  logic        start,
  input  muldiv_op_e  op,
  input  logic [31:0] op_a,
  input  logic [31:0] op_b,
  output logic        stall,
  output logic        done,
  output logic [31:0] result
);

  typedef enum logic [2:0] {
    ST_IDLE     = 3'd0,
    ST_MUL_CALC = 3'd1,
    ST_DIV_RUN  = 3'd2,
    ST_DONE     = 3'd3
  } state_e;

  state_e state_q;

  // Multiplier pipeline registers (mapped to Artix-7 DSP48E1)
  logic signed [32:0] mul_a_q, mul_b_q;
  /* verilator lint_off UNUSEDSIGNAL */
  (* use_dsp = "yes" *)
  logic signed [65:0] mul_prod_q;
  /* verilator lint_on UNUSEDSIGNAL */
  logic               mul_hi_q;

  // Divider registers
  logic [31:0] div_quot_q;
  logic [31:0] div_rem_q;
  logic [31:0] div_divisor_q;
  logic [4:0]  div_cnt_q;
  logic        div_quot_neg_q;
  logic        div_rem_neg_q;
  logic        div_is_rem_q;
  logic [31:0] div_result_q;
  logic        is_div_mode_q;

  // Combinational operand decode for start cycle
  logic is_div_op;
  assign is_div_op = op[2]; // 1xx = DIV/DIVU/REM/REMU, 0xx = MUL/MULH/MULHSU/MULHU

  logic a_is_signed, b_is_signed;
  always_comb begin
    case (op)
      MULDIV_MUL, MULDIV_MULH, MULDIV_DIV, MULDIV_REM: begin
        a_is_signed = 1'b1;
        b_is_signed = 1'b1;
      end
      MULDIV_MULHSU: begin
        a_is_signed = 1'b1;
        b_is_signed = 1'b0;
      end
      default: begin
        a_is_signed = 1'b0;
        b_is_signed = 1'b0;
      end
    endcase
  end

  logic [31:0] abs_a, abs_b;
  assign abs_a = (a_is_signed && op_a[31]) ? (~op_a + 32'd1) : op_a;
  assign abs_b = (b_is_signed && op_b[31]) ? (~op_b + 32'd1) : op_b;

  // Iterative restoring division step
  logic [32:0] rem_shifted;
  logic [32:0] rem_diff;
  logic [31:0] next_quot, next_rem;
  assign rem_shifted = {div_rem_q, div_quot_q[31]};
  assign rem_diff    = rem_shifted - {1'b0, div_divisor_q};
  assign next_quot   = !rem_diff[32] ? {div_quot_q[30:0], 1'b1} : {div_quot_q[30:0], 1'b0};
  assign next_rem    = !rem_diff[32] ? rem_diff[31:0]           : rem_shifted[31:0];

  always_ff @(posedge clk) begin
    if (rst) begin
      state_q        <= ST_IDLE;
      mul_a_q        <= 33'sd0;
      mul_b_q        <= 33'sd0;
      mul_prod_q     <= 66'sd0;
      mul_hi_q       <= 1'b0;
      div_quot_q     <= 32'd0;
      div_rem_q      <= 32'd0;
      div_divisor_q  <= 32'd0;
      div_cnt_q      <= 5'd0;
      div_quot_neg_q <= 1'b0;
      div_rem_neg_q  <= 1'b0;
      div_is_rem_q   <= 1'b0;
      div_result_q   <= 32'd0;
      is_div_mode_q  <= 1'b0;
    end else begin
      case (state_q)
        ST_IDLE: begin
          if (start) begin
            is_div_mode_q <= is_div_op;
            if (!is_div_op) begin
              // Multiply start: register 33-bit operands
              mul_a_q  <= $signed({(a_is_signed ? op_a[31] : 1'b0), op_a});
              mul_b_q  <= $signed({(b_is_signed ? op_b[31] : 1'b0), op_b});
              mul_hi_q <= (op != MULDIV_MUL);
              state_q  <= ST_MUL_CALC;
            end else begin
              // Divide/Remainder start: check RISC-V spec corner cases first
              div_is_rem_q <= op[1]; // REM or REMU
              if (op_b == 32'd0) begin
                div_result_q <= op[1] ? op_a : 32'hFFFF_FFFF;
                state_q      <= ST_DONE;
              end else if (a_is_signed && (op_a == 32'h8000_0000) && (op_b == 32'hFFFF_FFFF)) begin
                div_result_q <= op[1] ? 32'd0 : 32'h8000_0000;
                state_q      <= ST_DONE;
              end else begin
                div_quot_q     <= abs_a;
                div_rem_q      <= 32'd0;
                div_divisor_q  <= abs_b;
                div_cnt_q      <= 5'd31;
                div_quot_neg_q <= a_is_signed && (op_a[31] ^ op_b[31]);
                div_rem_neg_q  <= a_is_signed && op_a[31];
                state_q        <= ST_DIV_RUN;
              end
            end
          end
        end

        ST_MUL_CALC: begin
          mul_prod_q <= mul_a_q * mul_b_q;
          state_q    <= ST_DONE;
        end

        ST_DIV_RUN: begin
          div_rem_q  <= next_rem;
          div_quot_q <= next_quot;

          if (div_cnt_q == 5'd0) begin
            if (div_is_rem_q) begin
              div_result_q <= div_rem_neg_q ? (~next_rem + 32'd1) : next_rem;
            end else begin
              div_result_q <= div_quot_neg_q ? (~next_quot + 32'd1) : next_quot;
            end
            state_q <= ST_DONE;
          end else begin
            div_cnt_q <= div_cnt_q - 5'd1;
          end
        end

        ST_DONE: begin
          state_q <= ST_IDLE;
        end

        default: state_q <= ST_IDLE;
      endcase
    end
  end

  assign done  = (state_q == ST_DONE);
  assign stall = (start && (state_q == ST_IDLE)) ||
                 (state_q == ST_MUL_CALC) ||
                 (state_q == ST_DIV_RUN);

  always_comb begin
    if (is_div_mode_q) begin
      result = div_result_q;
    end else begin
      result = mul_hi_q ? mul_prod_q[63:32] : mul_prod_q[31:0];
    end
  end

endmodule
