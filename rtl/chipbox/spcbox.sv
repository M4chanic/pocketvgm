// SNES SPC player on the PocketVGM clock/ARAM infrastructure.
// SPC700, DSP and parser are vendored from nand2mario/nanospc (GPL-3.0).
module spcbox #(
    parameter CLK_HZ = 57_120_000
) (
    input wire clk,
    input wire reset,
    input wire pause,
    input wire load_wr,
    input wire [16:0] load_addr,
    input wire [7:0] load_data,
    input wire start,
    output wire ready,
    output wire signed [15:0] audio_l,
    output wire signed [15:0] audio_r,
    output wire audio_valid,
    output wire [15:0] debug_pc,
    output wire debug_stopped,
    output reg [31:0] debug_audio_count = 0
);
  localparam [31:0] SPC_PHASE_INC = 32'((64'd24_750_000 << 32) / CLK_HZ);
  reg [31:0] spc_phase = 0;
  reg spc_ce = 0;
  wire spc_clk = (CLK_HZ == 24_750_000) ? (clk & ~pause) : spc_ce;

  always @(posedge clk) begin
    if (reset) begin
      spc_phase <= 0;
      spc_ce <= 0;
    end else if (CLK_HZ == 24_750_000) begin
      spc_phase <= 0;
      spc_ce <= 1;
    end else if (!pause) begin
      {spc_ce, spc_phase} <= {1'b0, spc_phase} + {1'b0, SPC_PHASE_INC};
    end
  end

  reg start_req_t = 0;
  always @(posedge clk) begin
    if (reset) start_req_t <= 0;
    else if (start) start_req_t <= ~start_req_t;
  end

  reg start_req_s1 = 0, start_req_s2 = 0, start_req_d = 0;
  reg parser_start = 0;
  reg [1:0] start_hold = 0;
  reg [5:0] reset_hold = 0;
  reg spc_reset = 1;
  reg playing = 0;
  wire parser_done;

  // Reset и parser обслуживаются в домене своих потребителей. Системный
  // импульс start сохраняется toggle-сигналом, поэтому не теряется между клоками.
  always @(posedge spc_clk or posedge reset) begin
    if (reset) begin
      start_req_s1 <= 0;
      start_req_s2 <= 0;
      start_req_d <= 0;
      parser_start <= 0;
      start_hold <= 0;
      reset_hold <= 0;
      spc_reset <= 1;
      playing <= 0;
    end else begin
      start_req_s1 <= start_req_t;
      start_req_s2 <= start_req_s1;
      start_req_d <= start_req_s2;
      parser_start <= start_hold != 0;
      if (start_req_s2 != start_req_d) begin
        start_hold <= 0;
        reset_hold <= 32;
        spc_reset <= 1;
        playing <= 0;
      end else begin
        spc_reset <= reset_hold != 0;
        if (reset_hold != 0) begin
          reset_hold <= reset_hold - 1'b1;
          if (reset_hold == 1) start_hold <= 2;
        end else if (start_hold != 0) begin
          start_hold <= start_hold - 1'b1;
        end
        if (parser_done && reset_hold == 0 && start_hold == 0 && !spc_reset) playing <= 1;
      end
    end
  end
  assign ready = playing;

  wire smp_en, smp_we_n;
  wire [15:0] smp_a;
  wire [7:0] smp_do, smp_di;
  wire [15:0] ram_a;
  wire [7:0] ram_di, ram_do;
  wire ram_wr;
  wire last_phase;
  wire [2:0] phase;
  wire parser_rd;
  wire [16:0] parser_a;
  wire cpu_dbg_wr, smp_dbg_wr, dsp_dbg_wr;
  wire [7:0] smpcpu_dbg_reg, smpcpu_dbg_din;
  wire [7:0] dsp_dbg_reg, dsp_dbg_din;
  wire snd_rdy;
  wire [15:0] dsp_audio_l, dsp_audio_r;

  // 256-byte SPC header + 64 KiB ARAM + 128 bytes of DSP register image.
  // Separate power-of-two arrays allow Quartus to infer M10K blocks.
  (* ramstyle = "M10K, no_rw_check" *) reg [7:0] spc_header[0:255];
  (* ramstyle = "M10K, no_rw_check" *) reg [7:0] spc_aram[0:65535];
  (* ramstyle = "M10K, no_rw_check" *) reg [7:0] spc_dsp[0:127];
  (* ramstyle = "logic" *) reg [7:0] spc_smp[0:15];
  reg [7:0] aram_out = 0, parser_data = 0;
  wire [15:0] load_aram_addr = load_addr[15:0] - 16'h100;
  wire parser_dsp = parser_a >= 17'h10100;
  wire parser_smp = parser_a >= 17'h1F0 && parser_a < 17'h200;

  always @(posedge clk) begin
    if (load_wr && load_addr < 17'h100) spc_header[load_addr[7:0]] <= load_data;
  end
  always @(posedge clk) begin
    if (load_wr && load_addr >= 17'h100 && load_addr < 17'h10100)
      spc_aram[load_aram_addr] <= load_data;
    else if (ram_wr) spc_aram[ram_a] <= ram_di;
    else aram_out <= spc_aram[ram_a];
  end
  always @(posedge clk) begin
    if (load_wr && load_addr >= 17'h10100 && load_addr < 17'h10180)
      spc_dsp[load_addr[6:0]] <= load_data;
  end
  always @(posedge clk) begin
    if (load_wr && load_addr >= 17'h1F0 && load_addr < 17'h200)
      spc_smp[load_addr[3:0]] <= load_data;
  end
  always @(posedge clk) begin
    if (parser_rd)
      parser_data <= parser_dsp ? spc_dsp[parser_a[6:0]] :
                     parser_smp ? spc_smp[parser_a[3:0]] : spc_header[parser_a[7:0]];
  end

  SMP smp (
    .CLK(spc_clk), .RST_N(~reset & ~spc_reset),
    .ENABLE(playing & smp_en & last_phase),
    .A(smp_a), .DI(smp_di), .DO(smp_do), .WE_N(smp_we_n),
    .PA(), .PARD_N(1'b1), .PAWR_N(1'b1), .CPU_DI(8'b0), .CPU_DO(),
    .CS(1'b0), .CS_N(1'b1),
    .DBG_REG(smpcpu_dbg_reg), .DBG_DAT_IN(smpcpu_dbg_din),
    .DBG_SMP_DAT(), .DBG_CPU_DAT(),
    .DBG_CPU_DAT_WR(cpu_dbg_wr), .DBG_SMP_DAT_WR(smp_dbg_wr), .BRK_OUT(),
    .DBG_PC(debug_pc), .DBG_STOPPED(debug_stopped)
  );

  DSP dsp (
    .CLK(spc_clk), .RST_N(~reset & ~spc_reset), .ENABLE(playing),
    .PHASE(phase), .LAST_PHASE(last_phase),
    .SMP_EN(smp_en), .SMP_A(smp_a), .SMP_DO(smp_do), .SMP_DI(smp_di),
    .SMP_WE_N(smp_we_n), .RAM_A(ram_a), .RAM_DI(aram_out),
    .RAM_DO(ram_di), .RAM_WR(ram_wr), .LRCK(), .BCK(), .SDAT(),
    .SND_RDY(snd_rdy), .AUDIO_L(dsp_audio_l), .AUDIO_R(dsp_audio_r),
    .DBG_REG(dsp_dbg_reg), .DBG_DAT_IN(dsp_dbg_din),
    .DBG_DAT_OUT(), .DBG_DAT_WR(dsp_dbg_wr)
  );

  spc_parser parser (
    .clk(spc_clk), .resetn(~reset & ~spc_reset), .start(parser_start), .done(parser_done),
    .parser_rd(parser_rd), .parser_a(parser_a), .aram_dout(parser_data),
    .cpu_dbg_wr(cpu_dbg_wr), .smp_dbg_wr(smp_dbg_wr),
    .smpcpu_dbg_reg(smpcpu_dbg_reg), .smpcpu_dbg_din(smpcpu_dbg_din),
    .dsp_dbg_wr(dsp_dbg_wr), .dsp_dbg_reg(dsp_dbg_reg), .dsp_dbg_din(dsp_dbg_din)
  );

  reg snd_rdy_d = 0;
  always @(posedge clk) begin
    snd_rdy_d <= snd_rdy;
    if (reset || start) debug_audio_count <= 0;
    else if (snd_rdy & ~snd_rdy_d) debug_audio_count <= debug_audio_count + 1'b1;
  end
  assign audio_l = $signed(dsp_audio_l);
  assign audio_r = $signed(dsp_audio_r);
  assign audio_valid = snd_rdy & ~snd_rdy_d;
endmodule
