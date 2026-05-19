// Deterministic 1-cycle synchronous Dual-Port Read Instruction BRAM (32 KB = 8192 x 32-bit)
// Port A: Instruction fetch; Port B: Read-only data access (.rodata constants)
// Uses the same 8 x RAMB36E1 blocks on Artix-7 (native dual-port BRAM)
`timescale 1ns/1ps

module iram #(
  parameter int    DEPTH_WORDS = 8192,
  parameter string INIT_FILE   = ""
) (
  input  logic                            clk,

  // Port A (Instruction Fetch)
  input  logic                            en,
  input  logic [$clog2(DEPTH_WORDS)-1:0]  addr,
  output logic [31:0]                     rdata,

  // Port B (Data Read for .rodata / constant pools)
  input  logic                            en_b,
  input  logic [$clog2(DEPTH_WORDS)-1:0]  addr_b,
  output logic [31:0]                     rdata_b
);

  (* ram_style = "block" *)
  logic [31:0] mem [0:DEPTH_WORDS-1];

  initial begin
    for (int i = 0; i < DEPTH_WORDS; i++) begin
      mem[i] = 32'h0000_0013; // NOP fill
    end
    if (INIT_FILE != "") begin
      $readmemh(INIT_FILE, mem);
    end
  end

  always_ff @(posedge clk) begin
    if (en) begin
      rdata <= mem[addr];
    end
  end

  always_ff @(posedge clk) begin
    if (en_b) begin
      rdata_b <= mem[addr_b];
    end
  end

endmodule
