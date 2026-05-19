// Mode-0 SPI Slave with 2-FF CDC Synchronizer Chains & True Dual-Port DRAM Port B Bridge
// Asynchronous ESP32-S3 SCLK/MOSI/CS_n inputs are oversampled at clk_sys (100 MHz) via
// ASYNC_REG = "TRUE" 2-FF chains (no derived/gated SCLK clock domain).
//
// SPI Protocol (Mode 0, CPOL=0, CPHA=0, MSB-first):
//   0x01 WRITE_DRAM  : [0x01, addr_hi, addr_lo, d0, d1, ...]     -> writes u_dram Port B (auto-inc)
//   0x02 READ_DRAM   : [0x02, addr_hi, addr_lo, 0x00, d0, ...]   -> reads u_dram Port B (auto-inc)
//   0x03 WRITE_CTRL  : [0x03, ctrl]  (bit0=start_req, bit1=mode_simd, bit2=clear_done)
//   0x04 READ_STATUS : [0x04, 0x00, status, rx_cnt_lo, 0xA1]
`timescale 1ns/1ps

module spi_slave (
  input  logic        clk_sys,
  input  logic        rst_sys,

  // External Asynchronous SPI Pins (ESP32-S3 Master on Pmod JA)
  input  logic        spi_cs_n,
  input  logic        spi_sclk,
  input  logic        spi_mosi,
  output logic        spi_miso,
  output logic        spi_done_irq,

  // Dual-Port DRAM Port B Master Interface (100 MHz domain)
  output logic        dram_en_b,
  output logic [3:0]  dram_we_b,
  output logic [13:0] dram_addr_b,
  output logic [31:0] dram_wdata_b,
  input  logic [31:0] dram_rdata_b,

  // MMIO Control / Status Handshake with RISC-V Core
  input  logic        cpu_done_set,
  input  logic        cpu_done_clr,
  output logic        spi_start_req,
  output logic        spi_mode_simd,
  output logic        spi_busy,
  output logic        spi_done,
  output logic [7:0]  spi_rx_count
);

  // -------------------------------------------------------------------------
  // 1. 2-FF CDC Synchronizers + Previous-Cycle Edge Detectors
  // -------------------------------------------------------------------------
  (* ASYNC_REG = "TRUE" *) logic cs_n_sync1_q = 1'b1, cs_n_sync2_q = 1'b1;
  (* ASYNC_REG = "TRUE" *) logic sclk_sync1_q = 1'b0, sclk_sync2_q = 1'b0;
  (* ASYNC_REG = "TRUE" *) logic mosi_sync1_q = 1'b0, mosi_sync2_q = 1'b0;

  logic cs_n_prev_q = 1'b1;
  logic sclk_prev_q = 1'b0;

  always_ff @(posedge clk_sys) begin
    if (rst_sys) begin
      cs_n_sync1_q <= 1'b1;
      cs_n_sync2_q <= 1'b1;
      cs_n_prev_q  <= 1'b1;
      sclk_sync1_q <= 1'b0;
      sclk_sync2_q <= 1'b0;
      sclk_prev_q  <= 1'b0;
      mosi_sync1_q <= 1'b0;
      mosi_sync2_q <= 1'b0;
    end else begin
      cs_n_sync1_q <= spi_cs_n;
      cs_n_sync2_q <= cs_n_sync1_q;
      cs_n_prev_q  <= cs_n_sync2_q;

      sclk_sync1_q <= spi_sclk;
      sclk_sync2_q <= sclk_sync1_q;
      sclk_prev_q  <= sclk_sync2_q;

      mosi_sync1_q <= spi_mosi;
      mosi_sync2_q <= mosi_sync1_q;
    end
  end

  wire cs_active = !cs_n_sync2_q;
  wire cs_fall   =  cs_n_prev_q && !cs_n_sync2_q;
  wire sclk_rise = !sclk_prev_q &&  sclk_sync2_q;
  wire sclk_fall =  sclk_prev_q && !sclk_sync2_q;

  // -------------------------------------------------------------------------
  // 2. SPI Transaction FSM & Byte-Granular DRAM Port B Engine
  // -------------------------------------------------------------------------
  typedef enum logic [2:0] {
    ST_CMD          = 3'd0,
    ST_ADDR_HI      = 3'd1,
    ST_ADDR_LO      = 3'd2,
    ST_WRITE_DATA   = 3'd3,
    ST_READ_DUMMY   = 3'd4,
    ST_READ_DATA    = 3'd5,
    ST_WRITE_CTRL   = 3'd6,
    ST_STATUS       = 3'd7
  } spi_state_e;

  localparam logic [7:0] CMD_WRITE_DRAM  = 8'h01;
  localparam logic [7:0] CMD_READ_DRAM   = 8'h02;
  localparam logic [7:0] CMD_WRITE_CTRL  = 8'h03;
  localparam logic [7:0] CMD_READ_STATUS = 8'h04;

  spi_state_e  state_q;
  logic [2:0]  bit_cnt_q;
  logic [6:0]  rx_shift_q;
  logic [7:0]  tx_shift_q, next_tx_byte_q;
  logic [7:0]  cmd_q;
  logic [15:0] addr_q;
  logic [1:0]  stat_idx_q;

  logic        start_req_q, mode_simd_q, done_q;
  logic [7:0]  rx_count_q;

  wire [7:0] rx_byte = {rx_shift_q, mosi_sync2_q};
  wire       byte_done = cs_active && sclk_rise && (bit_cnt_q == 3'd7);

  // Status bit mapping: [0]=done, [1]=start_req pending, [2]=mode_simd, [3]=cs_busy
  wire [7:0] live_status_byte = {4'd0, cs_active, mode_simd_q, start_req_q, done_q};

  always_ff @(posedge clk_sys) begin
    if (rst_sys) begin
      state_q        <= ST_CMD;
      bit_cnt_q      <= 3'd0;
      rx_shift_q     <= 7'd0;
      tx_shift_q     <= 8'h00;
      next_tx_byte_q <= 8'h00;
      cmd_q          <= 8'h00;
      addr_q         <= 16'd0;
      stat_idx_q     <= 2'd0;
      start_req_q    <= 1'b0;
      mode_simd_q    <= 1'b1; // Default to AI-SIMD mode
      done_q         <= 1'b0;
      rx_count_q     <= 8'd0;

      dram_en_b      <= 1'b0;
      dram_we_b      <= 4'b0000;
      dram_addr_b    <= 14'd0;
      dram_wdata_b   <= 32'd0;
    end else begin
      // Single-cycle BRAM enables by default
      dram_en_b <= 1'b0;
      dram_we_b <= 4'b0000;

      // CPU MMIO handshake
      if (cpu_done_set) begin
        start_req_q <= 1'b0;
        done_q      <= 1'b1;
      end else if (cpu_done_clr) begin
        done_q      <= 1'b0;
      end

      if (!cs_active || cs_fall) begin
        state_q        <= ST_CMD;
        bit_cnt_q      <= 3'd0;
        rx_shift_q     <= 7'd0;
        tx_shift_q     <= 8'h00;
        next_tx_byte_q <= 8'h00;
        stat_idx_q     <= 2'd0;
      end else begin
        // Sample MOSI on SCLK rising edge (SPI Mode 0)
        if (sclk_rise) begin
          rx_shift_q <= {rx_shift_q[5:0], mosi_sync2_q};
          if (bit_cnt_q == 3'd7) begin
            bit_cnt_q <= 3'd0;
          end else begin
            bit_cnt_q <= bit_cnt_q + 3'd1;
          end
        end

        // Shift MISO on SCLK falling edge (SPI Mode 0)
        if (sclk_fall) begin
          if (bit_cnt_q == 3'd0) begin
            tx_shift_q <= next_tx_byte_q;
          end else begin
            tx_shift_q <= {tx_shift_q[6:0], 1'b0};
          end
        end

        // Advance transaction FSM on completed byte
        if (byte_done) begin
          case (state_q)
            ST_CMD: begin
              cmd_q          <= rx_byte;
              next_tx_byte_q <= 8'h00;
              case (rx_byte)
                CMD_WRITE_DRAM,
                CMD_READ_DRAM:   state_q <= ST_ADDR_HI;
                CMD_WRITE_CTRL:  state_q <= ST_WRITE_CTRL;
                CMD_READ_STATUS: begin
                  state_q    <= ST_STATUS;
                  stat_idx_q <= 2'd0;
                end
                default:         state_q <= ST_CMD;
              endcase
            end

            ST_ADDR_HI: begin
              addr_q[15:8]   <= rx_byte;
              next_tx_byte_q <= 8'h00;
              state_q        <= ST_ADDR_LO;
            end

            ST_ADDR_LO: begin
              addr_q[7:0] <= rx_byte;
              if (cmd_q == CMD_WRITE_DRAM) begin
                state_q <= ST_WRITE_DATA;
              end else begin
                // Prefetch first 32-bit DRAM word during turnaround dummy byte
                dram_en_b      <= 1'b1;
                dram_we_b      <= 4'b0000;
                dram_addr_b    <= {addr_q[15:8], rx_byte[7:2]};
                next_tx_byte_q <= 8'h00;
                state_q        <= ST_READ_DUMMY;
              end
            end

            ST_WRITE_DATA: begin
              dram_en_b    <= 1'b1;
              dram_we_b    <= (4'b0001 << addr_q[1:0]);
              dram_addr_b  <= addr_q[15:2];
              dram_wdata_b <= {4{rx_byte}};
              addr_q       <= addr_q + 16'd1;
              rx_count_q   <= rx_count_q + 8'd1;
            end

            ST_READ_DUMMY: begin
              // Latch requested byte from prefetched dram_rdata_b and issue next word read
              case (addr_q[1:0])
                2'd0: next_tx_byte_q <= dram_rdata_b[7:0];
                2'd1: next_tx_byte_q <= dram_rdata_b[15:8];
                2'd2: next_tx_byte_q <= dram_rdata_b[23:16];
                2'd3: next_tx_byte_q <= dram_rdata_b[31:24];
              endcase
              dram_en_b   <= 1'b1;
              dram_we_b   <= 4'b0000;
              dram_addr_b <= addr_q[15:2] + ((addr_q[1:0] == 2'd3) ? 14'd1 : 14'd0);
              addr_q      <= addr_q + 16'd1;
              state_q     <= ST_READ_DATA;
            end

            ST_READ_DATA: begin
              case (addr_q[1:0])
                2'd0: next_tx_byte_q <= dram_rdata_b[7:0];
                2'd1: next_tx_byte_q <= dram_rdata_b[15:8];
                2'd2: next_tx_byte_q <= dram_rdata_b[23:16];
                2'd3: next_tx_byte_q <= dram_rdata_b[31:24];
              endcase
              dram_en_b   <= 1'b1;
              dram_we_b   <= 4'b0000;
              dram_addr_b <= addr_q[15:2] + ((addr_q[1:0] == 2'd3) ? 14'd1 : 14'd0);
              addr_q      <= addr_q + 16'd1;
            end

            ST_WRITE_CTRL: begin
              mode_simd_q <= rx_byte[1];
              if (rx_byte[0]) begin
                start_req_q <= 1'b1;
                done_q      <= 1'b0;
              end else if (rx_byte[2]) begin
                done_q <= 1'b0;
              end
              state_q <= ST_CMD;
            end

            ST_STATUS: begin
              case (stat_idx_q)
                2'd0:    next_tx_byte_q <= live_status_byte;
                2'd1:    next_tx_byte_q <= rx_count_q;
                default: next_tx_byte_q <= 8'hA1;
              endcase
              stat_idx_q <= stat_idx_q + 2'd1;
            end

            default: state_q <= ST_CMD;
          endcase
        end
      end
    end
  end

  assign spi_miso      = cs_active ? tx_shift_q[7] : 1'b0;
  assign spi_done_irq  = done_q;
  assign spi_start_req = start_req_q;
  assign spi_mode_simd = mode_simd_q;
  assign spi_busy      = cs_active;
  assign spi_done      = done_q;
  assign spi_rx_count  = rx_count_q;

endmodule
