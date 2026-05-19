// Deterministic 1-cycle True Dual-Port Data BRAM (64 KB = 16384 x 32-bit)
// Port A: CPU data access (byte-write enabled)
// Port B: External/DMA/SPI access (Phase 4, tied off in Phase 1)
// Vivado Block RAM inference template (16 x RAMB36E1 on Artix-7)
`timescale 1ns/1ps

module dram #(
  parameter int    DEPTH_WORDS = 16384,
  parameter string INIT_FILE   = ""
) (
  input  logic                            clk,

  // Port A (CPU)
  input  logic                            en_a,
  input  logic [3:0]                      we_a,
  input  logic [$clog2(DEPTH_WORDS)-1:0]  addr_a,
  input  logic [31:0]                     wdata_a,
  output logic [31:0]                     rdata_a,

  // Port B (Peripheral / SPI Master Interface)
  input  logic                            en_b,
  input  logic [3:0]                      we_b,
  input  logic [$clog2(DEPTH_WORDS)-1:0]  addr_b,
  input  logic [31:0]                     wdata_b,
  output logic [31:0]                     rdata_b
);

  (* ram_style = "block" *)
  logic [31:0] mem [0:DEPTH_WORDS-1];

  initial begin
    for (int i = 0; i < DEPTH_WORDS; i++) begin
      mem[i] = 32'h0000_0000;
    end
    if (INIT_FILE != "") begin
      $readmemh(INIT_FILE, mem);
    end
  end

  // Port A synchronous read-first with byte-write enables
  always_ff @(posedge clk) begin
    if (en_a) begin
      for (int i = 0; i < 4; i++) begin
        if (we_a[i]) begin
          mem[addr_a][i*8 +: 8] <= wdata_a[i*8 +: 8];
        end
      end
      rdata_a <= mem[addr_a];
    end
  end

  // Port B synchronous read-first with byte-write enables
  always_ff @(posedge clk) begin
    if (en_b) begin
      for (int i = 0; i < 4; i++) begin
        if (we_b[i]) begin
          mem[addr_b][i*8 +: 8] <= wdata_b[i*8 +: 8];
        end
      end
      rdata_b <= mem[addr_b];
    end
  end

endmodule
