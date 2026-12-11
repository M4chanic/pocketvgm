module dcfifo #(
    parameter intended_device_family = "Cyclone V",
    parameter lpm_numwords = 4,
    parameter lpm_showahead = "OFF",
    parameter lpm_type = "dcfifo",
    parameter lpm_width = 48,
    parameter lpm_widthu = 2,
    parameter overflow_checking = "ON",
    parameter rdsync_delaypipe = 5,
    parameter underflow_checking = "ON",
    parameter use_eab = "ON",
    parameter wrsync_delaypipe = 5
) (
    input  wire [lpm_width-1:0] data,
    input  wire rdclk,
    input  wire rdreq,
    input  wire wrclk,
    input  wire wrreq,
    output reg  [lpm_width-1:0] q = 0,
    output wire rdempty,
    input  wire aclr,
    output wire [1:0] eccstatus,
    output wire rdfull,
    output wire [lpm_widthu-1:0] rdusedw,
    output wire wrempty,
    output wire wrfull,
    output wire [lpm_widthu-1:0] wrusedw
);

  reg [lpm_width-1:0] memory [0:lpm_numwords-1];
  reg [lpm_widthu:0] write_pointer = 0;
  reg [lpm_widthu:0] read_pointer = 0;

  wire [lpm_widthu:0] used = write_pointer - read_pointer;
  assign rdempty = used == 0;
  assign wrfull = used >= lpm_numwords;
  assign rdfull = wrfull;
  assign wrempty = rdempty;
  assign rdusedw = used[lpm_widthu-1:0];
  assign wrusedw = used[lpm_widthu-1:0];
  assign eccstatus = 0;

  always @(posedge wrclk) begin
    if (wrreq && ~wrfull) begin
      memory[write_pointer[lpm_widthu-1:0]] <= data;
      write_pointer <= write_pointer + 1'b1;
    end
  end

  always @(posedge rdclk) begin
    if (rdreq && ~rdempty) begin
      q <= memory[read_pointer[lpm_widthu-1:0]];
      read_pointer <= read_pointer + 1'b1;
    end
  end

endmodule
