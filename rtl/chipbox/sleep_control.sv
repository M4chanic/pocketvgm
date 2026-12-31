// APF Sleep/Memories handshake. Запросы из домена Pocket и ответы плеера
// используют toggle-сигналы, поэтому повтор одинакового результата виден.
module sleep_control (
    input wire clk_74a,
    input wire clk_sys,

    input wire savestate_start,
    input wire savestate_load,
    input wire [3:0] sleep_result_t,
    output wire [1:0] sleep_req_t,

    output wire savestate_supported,
    output wire [31:0] savestate_addr,
    output wire [31:0] savestate_size,
    output wire [31:0] savestate_maxloadsize,
    output wire savestate_start_ack,
    output wire savestate_start_busy,
    output wire savestate_start_ok,
    output wire savestate_start_err,
    output wire savestate_load_ack,
    output wire savestate_load_busy,
    output wire savestate_load_ok,
    output wire savestate_load_err,
    output wire [15:0] sleep_debug
);
  assign savestate_supported = 1'b1;
  assign savestate_addr = 32'h4000_0000;
  assign savestate_size = 32'd512;
  assign savestate_maxloadsize = 32'd512;

  reg save_req_74 = 0, load_req_74 = 0;
  reg save_start_d = 0, load_start_d = 0;
  reg save_ack_74 = 0, load_ack_74 = 0;
  reg save_active_74 = 0, load_active_74 = 0;
  reg save_ok_74 = 0, save_err_74 = 0, load_ok_74 = 0, load_err_74 = 0;
  reg [3:0] save_count_74 = 0, load_count_74 = 0;
  reg [3:0] result_s1 = 0, result_s2 = 0, result_d = 0;

  assign sleep_debug = {
    save_count_74, load_count_74,
    save_active_74, save_ok_74, save_err_74,
    load_active_74, load_ok_74, load_err_74,
    save_ack_74, load_ack_74
  };

  assign savestate_start_ack = save_ack_74;
  assign savestate_load_ack = load_ack_74;

  assign savestate_start_busy = save_active_74;
  assign savestate_start_ok = save_ok_74;
  assign savestate_start_err = save_err_74;
  assign savestate_load_busy = load_active_74;
  assign savestate_load_ok = load_ok_74;
  assign savestate_load_err = load_err_74;

  always @(posedge clk_74a) begin
    result_s1 <= sleep_result_t;
    result_s2 <= result_s1;
    result_d <= result_s2;
    save_start_d <= savestate_start;
    load_start_d <= savestate_load;
    save_ack_74 <= 0;
    load_ack_74 <= 0;

    if (savestate_start && !save_start_d) begin
      save_req_74 <= ~save_req_74;
      save_count_74 <= save_count_74 + 1'b1;
      save_ack_74 <= 1;
      save_active_74 <= 1;
      save_ok_74 <= 0;
      save_err_74 <= 0;
    end
    if (savestate_load && !load_start_d) begin
      load_req_74 <= ~load_req_74;
      load_count_74 <= load_count_74 + 1'b1;
      load_ack_74 <= 1;
      load_active_74 <= 1;
      load_ok_74 <= 0;
      load_err_74 <= 0;
    end
    if (result_s2[0] != result_d[0]) begin
      save_active_74 <= 0;
      save_ok_74 <= 1;
    end
    if (result_s2[1] != result_d[1]) begin
      save_active_74 <= 0;
      save_err_74 <= 1;
    end
    if (result_s2[2] != result_d[2]) begin
      load_active_74 <= 0;
      load_ok_74 <= 1;
    end
    if (result_s2[3] != result_d[3]) begin
      load_active_74 <= 0;
      load_err_74 <= 1;
    end
  end

  reg save_req_s1 = 0, save_req_s2 = 0, load_req_s1 = 0, load_req_s2 = 0;
  always @(posedge clk_sys) begin
    save_req_s1 <= save_req_74;
    save_req_s2 <= save_req_s1;
    load_req_s1 <= load_req_74;
    load_req_s2 <= load_req_s1;
  end
  assign sleep_req_t = {load_req_s2, save_req_s2};
endmodule
