// 64-bit Hardware Performance Counter CSRs (mcycle/mcycleh, minstret/minstreth)
// Includes read-only user aliases (cycle/cycleh, instret/instreth)
`timescale 1ns/1ps

module csr_unit (
  input  logic        clk,
  input  logic        rst,
  input  logic        halt,
  input  logic        instret_inc,

  // CSR access (EX stage)
  input  logic        csr_en,
  input  logic [1:0]  csr_op,
  input  logic [11:0] csr_addr,
  input  logic [31:0] csr_wdata,
  input  logic        csr_we_req,
  output logic [31:0] csr_rdata
);

  localparam logic [11:0] CSR_MCYCLE    = 12'hB00;
  localparam logic [11:0] CSR_MINSTRET  = 12'hB02;
  localparam logic [11:0] CSR_MCYCLEH   = 12'hB80;
  localparam logic [11:0] CSR_MINSTRETH = 12'hB82;

  localparam logic [11:0] CSR_CYCLE     = 12'hC00;
  localparam logic [11:0] CSR_INSTRET   = 12'hC02;
  localparam logic [11:0] CSR_CYCLEH    = 12'hC80;
  localparam logic [11:0] CSR_INSTRETH  = 12'hC82;

  logic [63:0] mcycle_q, minstret_q;
  logic [31:0] next_csr_val;
  logic        do_write;

  // Read mux
  always_comb begin
    case (csr_addr)
      CSR_MCYCLE,    CSR_CYCLE:    csr_rdata = mcycle_q[31:0];
      CSR_MCYCLEH,   CSR_CYCLEH:   csr_rdata = mcycle_q[63:32];
      CSR_MINSTRET,  CSR_INSTRET:  csr_rdata = minstret_q[31:0];
      CSR_MINSTRETH, CSR_INSTRETH: csr_rdata = minstret_q[63:32];
      default:                     csr_rdata = 32'd0;
    endcase
  end

  // Write value computation (RW / RS / RC)
  always_comb begin
    do_write     = csr_en && csr_we_req;
    next_csr_val = csr_rdata;
    case (csr_op)
      2'b01:   next_csr_val = csr_wdata;               // CSRRW / CSRRWI
      2'b10:   next_csr_val = csr_rdata | csr_wdata;   // CSRRS / CSRRSI
      2'b11:   next_csr_val = csr_rdata & ~csr_wdata;  // CSRRC / CSRRCI
      default: do_write     = 1'b0;
    endcase
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      mcycle_q   <= 64'd0;
      minstret_q <= 64'd0;
    end else begin
      // mcycle update
      if (do_write && (csr_addr == CSR_MCYCLE)) begin
        mcycle_q[31:0] <= next_csr_val;
      end else if (do_write && (csr_addr == CSR_MCYCLEH)) begin
        mcycle_q[63:32] <= next_csr_val;
      end else if (!halt) begin
        mcycle_q <= mcycle_q + 64'd1;
      end

      // minstret update
      if (do_write && (csr_addr == CSR_MINSTRET)) begin
        minstret_q[31:0] <= next_csr_val;
      end else if (do_write && (csr_addr == CSR_MINSTRETH)) begin
        minstret_q[63:32] <= next_csr_val;
      end else if (instret_inc) begin
        minstret_q <= minstret_q + 64'd1;
      end
    end
  end

endmodule
