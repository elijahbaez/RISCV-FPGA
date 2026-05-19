// Phase 4 Basys 3 SoC Top-Level
// 100 MHz 5-Stage RV32IM + mac4.s8 Core + 32KB IRAM + 64KB Dual-Port DRAM
// + Mode-0 SPI Slave (2-FF CDC on Pmod JA) + 76.8KB VRAM + 640x480@60Hz VGA Telemetry
`timescale 1ns/1ps

module basys3_top
  import rv32_pkg::*;
#(
  parameter string IRAM_INIT_FILE   = "fw/phase4_soc_fw.hex",
  parameter int    SEG_REFRESH_BITS = 18
) (
  input  logic        clk,
  input  logic        btnC,
  input  logic [15:0] sw,
  output logic [15:0] led,
  output logic [6:0]  seg,
  output logic        dp,
  output logic [3:0]  an,

  // Pmod JA: Asynchronous Mode-0 SPI Slave + DONE IRQ (ESP32-S3 Host Link)
  input  logic        spi_cs_n,
  input  logic        spi_sclk,
  input  logic        spi_mosi,
  output logic        spi_miso,
  output logic        spi_done_irq,

  // VGA Connector (640x480 @ 60 Hz, RGB444)
  output logic [3:0]  vgaRed,
  output logic [3:0]  vgaGreen,
  output logic [3:0]  vgaBlue,
  output logic        Hsync,
  output logic        Vsync
);

  // -------------------------------------------------------------------------
  // 1. MMCM Clock Generation (100 MHz System + 25.175 MHz VGA Pixel) & Resets
  // -------------------------------------------------------------------------
  logic clk_sys, clk_pix, mmcm_locked;
  clk_gen u_clk_gen (
    .clk_in_100m (clk),
    .clk_sys     (clk_sys),
    .clk_pix     (clk_pix),
    .locked      (mmcm_locked)
  );

  (* ASYNC_REG = "TRUE" *) logic [2:0] rst_sync_q = 3'b111;
  logic       rst;
  always_ff @(posedge clk_sys) begin
    if (!mmcm_locked) begin
      rst_sync_q <= 3'b111;
    end else begin
      rst_sync_q <= {rst_sync_q[1:0], btnC};
    end
  end
  assign rst = rst_sync_q[2];

  (* ASYNC_REG = "TRUE" *) logic [2:0] pix_rst_sync_q = 3'b111;
  logic pix_rst;
  always_ff @(posedge clk_pix) begin
    if (!mmcm_locked) begin
      pix_rst_sync_q <= 3'b111;
    end else begin
      pix_rst_sync_q <= {pix_rst_sync_q[1:0], btnC};
    end
  end
  assign pix_rst = pix_rst_sync_q[2];

  // 2-FF synchronizer for mechanical slide switches (100 MHz domain)
  (* ASYNC_REG = "TRUE" *) logic [15:0] sw_meta_q;
  (* ASYNC_REG = "TRUE" *) logic [15:0] sw_sync_q;
  always_ff @(posedge clk_sys) begin
    if (rst) begin
      sw_meta_q <= 16'd0;
      sw_sync_q <= 16'd0;
    end else begin
      sw_meta_q <= sw;
      sw_sync_q <= sw_meta_q;
    end
  end

  // -------------------------------------------------------------------------
  // 2. Core Buses & Address Decode
  // 0x0000_xxxx : IRAM Port B (RO .rodata)
  // 0x1000_xxxx : DRAM Port A (RW 64 KB; Port B owned by SPI Slave)
  // 0x2000_xxxx : MMIO Registers
  // 0x3000_xxxx : VRAM Port A (RW 76.8 KB 640x480@2bpp; Port B owned by VGA)
  // -------------------------------------------------------------------------
  logic        imem_en;
  logic [31:0] imem_addr, imem_rdata;

  logic        dmem_en;
  logic [3:0]  dmem_we;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;

  logic        wb_valid, wb_rf_we, dbg_halt, dbg_illegal;
  logic [31:0] wb_pc, wb_rd_data;
  logic [4:0]  wb_rd_addr;

  logic sel_iram_d, sel_dram, sel_mmio, sel_vram;
  assign sel_iram_d = (dmem_addr[31:28] == 4'h0);
  assign sel_dram   = (dmem_addr[31:28] == 4'h1);
  assign sel_mmio   = (dmem_addr[31:28] == 4'h2);
  assign sel_vram   = (dmem_addr[31:28] == 4'h3);

  // 32 KB Dual-Port Read Instruction BRAM
  logic [31:0] iram_rdata_b;
  iram #(
    .DEPTH_WORDS (8192),
    .INIT_FILE   (IRAM_INIT_FILE)
  ) u_iram (
    .clk     (clk_sys),
    .en      (imem_en),
    .addr    (imem_addr[14:2]),
    .rdata   (imem_rdata),
    .en_b    (dmem_en && sel_iram_d),
    .addr_b  (dmem_addr[14:2]),
    .rdata_b (iram_rdata_b)
  );

  // 64 KB True Dual-Port Data BRAM (Port A = CPU, Port B = SPI Slave DMA)
  logic        spi_dram_en_b;
  logic [3:0]  spi_dram_we_b;
  logic [13:0] spi_dram_addr_b;
  logic [31:0] spi_dram_wdata_b;
  logic [31:0] dram_rdata_a, dram_rdata_b;

  dram #(
    .DEPTH_WORDS (16384),
    .INIT_FILE   ("")
  ) u_dram (
    .clk     (clk_sys),
    .en_a    (dmem_en && sel_dram),
    .we_a    (sel_dram ? dmem_we : 4'b0000),
    .addr_a  (dmem_addr[15:2]),
    .wdata_a (dmem_wdata),
    .rdata_a (dram_rdata_a),
    .en_b    (spi_dram_en_b),
    .we_b    (spi_dram_we_b),
    .addr_b  (spi_dram_addr_b),
    .wdata_b (spi_dram_wdata_b),
    .rdata_b (dram_rdata_b)
  );

  // Mode-0 SPI Slave + 2-FF CDC
  logic       cpu_done_set, cpu_done_clr;
  logic       spi_start_req, spi_mode_simd, spi_busy, spi_done;
  logic [7:0] spi_rx_count;

  spi_slave u_spi_slave (
    .clk_sys       (clk_sys),
    .rst_sys       (rst),
    .spi_cs_n      (spi_cs_n),
    .spi_sclk      (spi_sclk),
    .spi_mosi      (spi_mosi),
    .spi_miso      (spi_miso),
    .spi_done_irq  (spi_done_irq),
    .dram_en_b     (spi_dram_en_b),
    .dram_we_b     (spi_dram_we_b),
    .dram_addr_b   (spi_dram_addr_b),
    .dram_wdata_b  (spi_dram_wdata_b),
    .dram_rdata_b  (dram_rdata_b),
    .cpu_done_set  (cpu_done_set),
    .cpu_done_clr  (cpu_done_clr),
    .spi_start_req (spi_start_req),
    .spi_mode_simd (spi_mode_simd),
    .spi_busy      (spi_busy),
    .spi_done      (spi_done),
    .spi_rx_count  (spi_rx_count)
  );

  // 76.8 KB Dual-Clock Framebuffer BRAM + 640x480@60Hz VGA Controller
  logic        vga_vram_en;
  logic [14:0] vga_vram_addr;
  logic [31:0] vram_rdata_a, vram_rdata_b;

  vram u_vram (
    .clk_a   (clk_sys),
    .en_a    (dmem_en && sel_vram),
    .we_a    (sel_vram ? dmem_we : 4'b0000),
    .addr_a  (dmem_addr[16:2]),
    .wdata_a (dmem_wdata),
    .rdata_a (vram_rdata_a),
    .clk_b   (clk_pix),
    .en_b    (vga_vram_en),
    .addr_b  (vga_vram_addr),
    .rdata_b (vram_rdata_b)
  );

  vga_ctrl u_vga (
    .clk_pix    (clk_pix),
    .rst_pix    (pix_rst),
    .vram_en    (vga_vram_en),
    .vram_addr  (vga_vram_addr),
    .vram_rdata (vram_rdata_b),
    .vga_r      (vgaRed),
    .vga_g      (vgaGreen),
    .vga_b      (vgaBlue),
    .hsync      (Hsync),
    .vsync      (Vsync)
  );

  // 100 MHz 5-Stage Pipelined RV32IM + mac4.s8 Core
  rv32im_pipe_core #(
    .RESET_ADDR (IRAM_BASE)
  ) u_core (
    .clk         (clk_sys),
    .rst         (rst),
    .imem_en     (imem_en),
    .imem_addr   (imem_addr),
    .imem_rdata  (imem_rdata),
    .dmem_en     (dmem_en),
    .dmem_we     (dmem_we),
    .dmem_addr   (dmem_addr),
    .dmem_wdata  (dmem_wdata),
    .dmem_rdata  (dmem_rdata),
    .wb_valid    (wb_valid),
    .wb_pc       (wb_pc),
    .wb_rf_we    (wb_rf_we),
    .wb_rd_addr  (wb_rd_addr),
    .wb_rd_data  (wb_rd_data),
    .dbg_halt    (dbg_halt),
    .dbg_illegal (dbg_illegal)
  );

  // -------------------------------------------------------------------------
  // 3. MMIO Registers (1-cycle synchronous read to match BRAM latency)
  //   0x2000_0000 [RW]: LED[15:0]
  //   0x2000_0004 [RW]: SEG_HEX[15:0]
  //   0x2000_0008 [RO]: SW[15:0]
  //   0x2000_000C [RO]: SPI_STATUS {rx_cnt[7:0], 4'd0, done, busy, mode_simd, start_req}
  //   0x2000_0010 [WO]: SPI_ACK    (wdata[0]=done_set & clear start_req, wdata[1]=done_clr)
  // -------------------------------------------------------------------------
  logic [15:0] led_q, seg_hex_q;
  logic [31:0] mmio_rdata_q;
  logic [1:0]  dmem_src_q;

  always_ff @(posedge clk_sys) begin
    if (rst) begin
      led_q        <= 16'd0;
      seg_hex_q    <= 16'h0000;
      mmio_rdata_q <= 32'd0;
      dmem_src_q   <= 2'd1;
      cpu_done_set <= 1'b0;
      cpu_done_clr <= 1'b0;
    end else begin
      cpu_done_set <= 1'b0;
      cpu_done_clr <= 1'b0;

      if (dmem_en) begin
        if (sel_vram)        dmem_src_q <= 2'd3;
        else if (sel_mmio)   dmem_src_q <= 2'd2;
        else if (sel_iram_d) dmem_src_q <= 2'd0;
        else                 dmem_src_q <= 2'd1;
      end

      if (dmem_en && sel_mmio) begin
        if (|dmem_we) begin
          case (dmem_addr[7:2])
            6'h00: begin
              if (dmem_we[0]) led_q[7:0]  <= dmem_wdata[7:0];
              if (dmem_we[1]) led_q[15:8] <= dmem_wdata[15:8];
            end
            6'h01: begin
              if (dmem_we[0]) seg_hex_q[7:0]  <= dmem_wdata[7:0];
              if (dmem_we[1]) seg_hex_q[15:8] <= dmem_wdata[15:8];
            end
            6'h04: begin
              if (dmem_we[0]) begin
                cpu_done_set <= dmem_wdata[0];
                cpu_done_clr <= dmem_wdata[1];
              end
            end
            default: ;
          endcase
        end else begin
          case (dmem_addr[7:2])
            6'h00: mmio_rdata_q <= {16'd0, led_q};
            6'h01: mmio_rdata_q <= {16'd0, seg_hex_q};
            6'h02: mmio_rdata_q <= {16'd0, sw_sync_q};
            6'h03: mmio_rdata_q <= {16'd0, spi_rx_count, 4'd0, spi_done, spi_busy, spi_mode_simd, spi_start_req};
            default: mmio_rdata_q <= 32'd0;
          endcase
        end
      end
    end
  end

  always_comb begin
    case (dmem_src_q)
      2'd0:    dmem_rdata = iram_rdata_b;
      2'd2:    dmem_rdata = mmio_rdata_q;
      2'd3:    dmem_rdata = vram_rdata_a;
      default: dmem_rdata = dram_rdata_a;
    endcase
  end
  assign led = led_q;

  // 4-Digit 7-Segment Display Multiplexer
  seven_seg_mux #(
    .REFRESH_BITS (SEG_REFRESH_BITS)
  ) u_seven_seg (
    .clk     (clk_sys),
    .rst     (rst),
    .hex_val (seg_hex_q),
    .seg     (seg),
    .dp      (dp),
    .an      (an)
  );

  // Unused debug/bus slice sink for clean lint
  logic _unused_ok;
  assign _unused_ok = &{
    1'b0,
    imem_addr[31:15], imem_addr[1:0],
    dmem_addr[27:17], dmem_addr[1:0],
    wb_valid, wb_pc, wb_rf_we, wb_rd_addr, wb_rd_data,
    dbg_halt, dbg_illegal
  };

endmodule
