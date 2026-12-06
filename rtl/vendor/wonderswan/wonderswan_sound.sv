// WonderSwan sound, adapted from agg23/openfpga-wonderswan (073213a2).
// Original RTL: sound.vhd and sound_module1..4.vhd, GPL-2.0; see LICENSE.
// CPU, savestates and sound DMA are removed. VGM writes registers and wave RAM.

module wswan_tone #(
    parameter [7:0] PITCH_L = 8'h80,
    parameter [7:0] PITCH_H = 8'h81,
    parameter [7:0] VOLUME = 8'h88,
    parameter VOICE = 0
) (
    input wire clk,
    input wire ce,
    input wire reset,
    input wire reg_wr,
    input wire [7:0] reg_addr,
    input wire [7:0] reg_data,
    input wire use_voice,
    input wire [3:0] voice_ctrl,
    output reg sample_request = 1,
    output reg [4:0] sample_pos = 0,
    input wire [3:0] channel_data,
    input wire channel_valid,
    output reg signed [8:0] sound_l = 0,
    output reg signed [8:0] sound_r = 0
);
  reg [10:0] pitch = 0;
  reg [10:0] pitch_count = 0;
  reg [7:0] volume = 0;
  reg [3:0] next_data = 0;
  wire [10:0] count_next = pitch_count - 11'd1;
  wire [7:0] product_l = {4'b0, next_data} * {4'b0, volume[7:4]};
  wire [7:0] product_r = {4'b0, next_data} * {4'b0, volume[3:0]};

  always @(posedge clk) begin
    if (reset) begin
      pitch <= 0;
      pitch_count <= 0;
      volume <= 0;
      next_data <= 0;
      sample_pos <= 0;
      sample_request <= 1;
      sound_l <= 0;
      sound_r <= 0;
    end else begin
      if (reg_wr) begin
        if (reg_addr == PITCH_L) pitch[7:0] <= reg_data;
        if (reg_addr == PITCH_H) pitch[10:8] <= reg_data[2:0];
        if (reg_addr == VOLUME) volume <= reg_data;
      end
      if (ce) begin
        if (VOICE != 0 && use_voice) begin
          sound_l <= 0;
          sound_r <= 0;
          if (voice_ctrl[2]) sound_l <= $signed({1'b0, volume});
          else if (voice_ctrl[3]) sound_l <= $signed({2'b0, volume[7:1]});
          if (voice_ctrl[0]) sound_r <= $signed({1'b0, volume});
          else if (voice_ctrl[1]) sound_r <= $signed({2'b0, volume[7:1]});
        end else begin
          pitch_count <= count_next;
          if (count_next == pitch) begin
            sample_request <= 1;
            pitch_count <= 0;
            sample_pos <= sample_pos + 1'b1;
            sound_l <= $signed({1'b0, product_l});
            sound_r <= $signed({1'b0, product_r});
          end
          if (channel_valid) begin
            sample_request <= 0;
            next_data <= channel_data;
          end
        end
      end
    end
  end
endmodule

module wswan_sweep (
    input wire clk,
    input wire ce,
    input wire reset,
    input wire reg_wr,
    input wire [7:0] reg_addr,
    input wire [7:0] reg_data,
    input wire use_sweep,
    output reg sample_request = 1,
    output reg [4:0] sample_pos = 0,
    input wire [3:0] channel_data,
    input wire channel_valid,
    output reg signed [8:0] sound_l = 0,
    output reg signed [8:0] sound_r = 0
);
  reg [10:0] pitch = 0;
  reg [10:0] pitch_count = 0;
  reg [7:0] volume = 0;
  reg [3:0] next_data = 0;
  reg [7:0] sweep_value = 0;
  reg [4:0] sweep_time = 0;
  reg [12:0] sweep_slow = 0;
  reg [4:0] sweep_counter = 0;
  wire [10:0] count_next = pitch_count - 11'd1;
  wire [7:0] product_l = {4'b0, next_data} * {4'b0, volume[7:4]};
  wire [7:0] product_r = {4'b0, next_data} * {4'b0, volume[3:0]};

  always @(posedge clk) begin
    if (reset) begin
      pitch <= 0;
      pitch_count <= 0;
      volume <= 0;
      next_data <= 0;
      sample_pos <= 0;
      sample_request <= 1;
      sound_l <= 0;
      sound_r <= 0;
      sweep_value <= 0;
      sweep_time <= 0;
      sweep_slow <= 0;
      sweep_counter <= 0;
    end else begin
      if (reg_wr) begin
        if (reg_addr == 8'h84) pitch[7:0] <= reg_data;
        if (reg_addr == 8'h85) pitch[10:8] <= reg_data[2:0];
        if (reg_addr == 8'h8A) volume <= reg_data;
        if (reg_addr == 8'h8C) sweep_value <= reg_data;
        if (reg_addr == 8'h8D) sweep_time <= reg_data[4:0];
      end
      if (ce) begin
        pitch_count <= count_next;
        if (count_next == pitch) begin
          sample_request <= 1;
          pitch_count <= 0;
          sample_pos <= sample_pos + 1'b1;
          sound_l <= $signed({1'b0, product_l});
          sound_r <= $signed({1'b0, product_r});
        end
        if (channel_valid) begin
          sample_request <= 0;
          next_data <= channel_data;
        end
        if (sweep_slow == 13'd8191) begin
          sweep_slow <= 0;
          if (use_sweep && sweep_counter == 0) begin
            sweep_counter <= sweep_time;
            pitch <= pitch + {{3{sweep_value[7]}}, sweep_value};
          end else begin
            sweep_counter <= sweep_counter - 1'b1;
          end
        end else begin
          sweep_slow <= sweep_slow + 1'b1;
        end
      end
    end
  end
endmodule

module wswan_noise (
    input wire clk,
    input wire ce,
    input wire reset,
    input wire reg_wr,
    input wire [7:0] reg_addr,
    input wire [7:0] reg_data,
    input wire use_noise,
    output reg sample_request = 1,
    output reg [4:0] sample_pos = 0,
    input wire [3:0] channel_data,
    input wire channel_valid,
    output reg signed [8:0] sound_l = 0,
    output reg signed [8:0] sound_r = 0
);
  reg [10:0] pitch = 0;
  reg [10:0] pitch_count = 0;
  reg [7:0] volume = 0;
  reg [3:0] next_data = 0;
  reg [4:0] noise_ctrl = 0;
  reg [14:0] random = 0;
  reg lfsr_out = 0;
  reg lfsr_bit;
  reg lfsr_result;
  wire [10:0] count_next = pitch_count - 11'd1;
  wire [7:0] product_l = {4'b0, next_data} * {4'b0, volume[7:4]};
  wire [7:0] product_r = {4'b0, next_data} * {4'b0, volume[3:0]};
  wire [7:0] noise_product_l = 8'd15 * volume[7:4];
  wire [7:0] noise_product_r = 8'd15 * volume[3:0];

  always @(posedge clk) begin
    if (reset) begin
      pitch <= 0;
      pitch_count <= 0;
      volume <= 0;
      next_data <= 0;
      sample_pos <= 0;
      sample_request <= 1;
      sound_l <= 0;
      sound_r <= 0;
      noise_ctrl <= 0;
      random <= 0;
      lfsr_out <= 0;
    end else begin
      if (reg_wr && reg_addr == 8'h8B) volume <= reg_data;
      if (ce) begin
        pitch_count <= count_next;
        if (count_next == pitch) begin
          pitch_count <= 0;
          if (use_noise) begin
            sound_l <= lfsr_out ? $signed({1'b0, noise_product_l}) : 9'sd0;
            sound_r <= lfsr_out ? $signed({1'b0, noise_product_r}) : 9'sd0;
          end else begin
            sample_request <= 1;
            sample_pos <= sample_pos + 1'b1;
            sound_l <= $signed({1'b0, product_l});
            sound_r <= $signed({1'b0, product_r});
          end
          if (noise_ctrl[4]) begin
            case (noise_ctrl[2:0])
              0: lfsr_bit = random[14];
              1: lfsr_bit = random[10];
              2: lfsr_bit = random[13];
              3: lfsr_bit = random[4];
              4: lfsr_bit = random[8];
              5: lfsr_bit = random[6];
              6: lfsr_bit = random[9];
              default: lfsr_bit = random[11];
            endcase
            lfsr_result = 1'b1 ^ random[7] ^ lfsr_bit;
            random <= {random[13:0], lfsr_result};
            lfsr_out <= lfsr_result;
          end
        end
        if (channel_valid) begin
          sample_request <= 0;
          next_data <= channel_data;
        end
      end
      if (reg_wr) begin
        if (reg_addr == 8'h86) pitch[7:0] <= reg_data;
        if (reg_addr == 8'h87) pitch[10:8] <= reg_data[2:0];
        if (reg_addr == 8'h8E) begin
          noise_ctrl <= {reg_data[4], 1'b0, reg_data[2:0]};
          if (reg_data[3]) begin
            random <= 0;
            lfsr_out <= 0;
          end
        end
        if (reg_addr == 8'h92) random[7:0] <= reg_data;
        if (reg_addr == 8'h93) random[14:8] <= reg_data[6:0];
      end
    end
  end
endmodule

module wonderswan_sound (
    input wire clk,
    input wire ce,
    input wire reset,
    input wire reg_wr,
    input wire [7:0] reg_addr,
    input wire [7:0] reg_data,
    input wire mem_wr,
    input wire [15:0] mem_addr,
    input wire [7:0] mem_data,
    output reg signed [15:0] audio_l = 0,
    output reg signed [15:0] audio_r = 0
);
  reg [7:0] wave_base = 0;
  reg [7:0] snd_ctrl = 0;
  reg [7:0] snd_output = 0;
  reg [3:0] voice_ctrl = 0;

  wire [4:0] sample_pos[0:3];
  wire sample_request[0:3];
  reg [3:0] channel_data[0:3];
  reg channel_valid[0:3];
  reg sample_read[0:3];
  wire signed [8:0] sound_l[0:3];
  wire signed [8:0] sound_r[0:3];

  (* ramstyle = "M10K, no_rw_check" *) reg [7:0] wave_ram_lo[0:8191];
  (* ramstyle = "M10K, no_rw_check" *) reg [7:0] wave_ram_hi[0:8191];
  wire [15:0] ram_addr = {2'b0, wave_base, channel_rr, sample_pos[channel_rr][4:2], 1'b0};
  reg [15:0] ram_data = 0;
  reg ram_valid = 0;
  reg [1:0] channel_rr = 0;
  reg [1:0] channel_rr_data = 0;
  reg [1:0] sample_nibble_data = 0;
  integer i;
  integer j;

  always @(posedge clk) begin
    if (reset) begin
      wave_base <= 0;
      snd_ctrl <= 0;
      snd_output <= 0;
      voice_ctrl <= 0;
    end else if (reg_wr) begin
      case (reg_addr)
        8'h8F: wave_base <= reg_data;
        8'h90: snd_ctrl <= reg_data;
        8'h91: snd_output <= reg_data;
        8'h94: voice_ctrl <= reg_data[3:0];
        default: ;
      endcase
    end
  end

  always @(posedge clk) begin
    ram_data <= {wave_ram_hi[ram_addr[13:1]], wave_ram_lo[ram_addr[13:1]]};
    if (mem_wr) begin
      if (mem_addr[0]) wave_ram_hi[mem_addr[13:1]] <= mem_data;
      else wave_ram_lo[mem_addr[13:1]] <= mem_data;
    end
  end

  // Номер канала и ниббл проходят через тот же такт задержки, что и RAM.
  // channel_valid удерживается до приёма каналом на его clock-enable.
  always @(posedge clk) begin
    if (reset) begin
      ram_valid <= 0;
      channel_rr <= 0;
      channel_rr_data <= 0;
      sample_nibble_data <= 0;
      for (i = 0; i < 4; i = i + 1) begin
        channel_data[i] <= 0;
        channel_valid[i] <= 0;
        sample_read[i] <= 0;
      end
    end else begin
      ram_valid <= 1;
      channel_rr <= channel_rr + 1'b1;
      channel_rr_data <= channel_rr;
      sample_nibble_data <= sample_pos[channel_rr][1:0];
      sample_read[channel_rr] <= sample_request[channel_rr];
      for (i = 0; i < 4; i = i + 1) begin
        if (!sample_request[i]) begin
          sample_read[i] <= 0;
          channel_valid[i] <= 0;
        end
      end
      if (ram_valid) begin
        case (sample_nibble_data)
          0: channel_data[channel_rr_data] <= ram_data[3:0];
          1: channel_data[channel_rr_data] <= ram_data[7:4];
          2: channel_data[channel_rr_data] <= ram_data[11:8];
          default: channel_data[channel_rr_data] <= ram_data[15:12];
        endcase
        if (sample_read[channel_rr_data]) channel_valid[channel_rr_data] <= 1;
      end
    end
  end

  wswan_tone #(.PITCH_L(8'h80), .PITCH_H(8'h81), .VOLUME(8'h88), .VOICE(0)) ch1 (
      .clk(clk), .ce(ce), .reset(reset), .reg_wr(reg_wr), .reg_addr(reg_addr), .reg_data(reg_data),
      .use_voice(1'b0), .voice_ctrl(4'b0), .sample_request(sample_request[0]), .sample_pos(sample_pos[0]),
      .channel_data(channel_data[0]), .channel_valid(channel_valid[0]), .sound_l(sound_l[0]), .sound_r(sound_r[0])
  );
  wswan_tone #(.PITCH_L(8'h82), .PITCH_H(8'h83), .VOLUME(8'h89), .VOICE(1)) ch2 (
      .clk(clk), .ce(ce), .reset(reset), .reg_wr(reg_wr), .reg_addr(reg_addr), .reg_data(reg_data),
      .use_voice(snd_ctrl[5]), .voice_ctrl(voice_ctrl), .sample_request(sample_request[1]), .sample_pos(sample_pos[1]),
      .channel_data(channel_data[1]), .channel_valid(channel_valid[1]), .sound_l(sound_l[1]), .sound_r(sound_r[1])
  );
  wswan_sweep ch3 (
      .clk(clk), .ce(ce), .reset(reset), .reg_wr(reg_wr), .reg_addr(reg_addr), .reg_data(reg_data),
      .use_sweep(snd_ctrl[6]), .sample_request(sample_request[2]), .sample_pos(sample_pos[2]),
      .channel_data(channel_data[2]), .channel_valid(channel_valid[2]), .sound_l(sound_l[2]), .sound_r(sound_r[2])
  );
  wswan_noise ch4 (
      .clk(clk), .ce(ce), .reset(reset), .reg_wr(reg_wr), .reg_addr(reg_addr), .reg_data(reg_data),
      .use_noise(snd_ctrl[7]), .sample_request(sample_request[3]), .sample_pos(sample_pos[3]),
      .channel_data(channel_data[3]), .channel_valid(channel_valid[3]), .sound_l(sound_l[3]), .sound_r(sound_r[3])
  );

  reg signed [13:0] sum_l;
  reg signed [13:0] sum_r;
  reg signed [13:0] mono;
  always @(posedge clk) begin
    if (reset) begin
      audio_l <= 0;
      audio_r <= 0;
    end else if (ce) begin
      sum_l = 0;
      sum_r = 0;
      for (j = 0; j < 4; j = j + 1) begin
        if (snd_ctrl[j]) begin
          sum_l = sum_l + {{5{sound_l[j][8]}}, sound_l[j]};
          sum_r = sum_r + {{5{sound_r[j][8]}}, sound_r[j]};
        end
      end
      if (snd_output[3]) begin
        audio_l <= {{2{sum_l[13]}}, sum_l} <<< 4;
        audio_r <= {{2{sum_r[13]}}, sum_r} <<< 4;
      end else if (snd_output[0]) begin
        mono = sum_l + sum_r;
        audio_l <= {{2{mono[13]}}, mono} <<< snd_output[2:1];
        audio_r <= {{2{mono[13]}}, mono} <<< snd_output[2:1];
      end
    end
  end
endmodule
