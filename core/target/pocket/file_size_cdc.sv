module file_size_cdc (
    input  wire        clk_write,
    input  wire        clk_read,
    input  wire        reset_n,

    input  wire [15:0] source_slot_id,
    input  wire [31:0] source_file_size,
    input  wire [15:0] requested_slot_id,
    output wire [31:0] requested_file_size
);

  reg [47:0] previous = {16'hFFFF, 32'b0};
  reg [47:0] published = {16'hFFFF, 32'b0};
  reg [3:0] stable = 0;

  wire [47:0] current = {source_slot_id, source_file_size};
  wire publish = reset_n && stable == 4'd7 && current != published;

  always @(posedge clk_write) begin
    if (~reset_n) begin
      previous <= {16'hFFFF, 32'b0};
      published <= {16'hFFFF, 32'b0};
      stable <= 0;
    end else begin
      previous <= current;
      if (current != previous) begin
        stable <= 0;
      end else if (stable != 4'hF) begin
        stable <= stable + 1'b1;
      end
      if (publish) begin
        published <= current;
      end
    end
  end

  wire [47:0] received;
  wire received_valid;
  reg mailbox_valid = 0;

  sync_fifo #(
      .WIDTH(48)
  ) file_size_mailbox (
      .clk_write(clk_write),
      .clk_read (clk_read),

      .write_en(publish),
      .data(current),

      .data_s(received),
      .write_en_s(received_valid)
  );

  always @(posedge clk_read) begin
    if (~reset_n) begin
      mailbox_valid <= 0;
    end else if (received_valid) begin
      mailbox_valid <= 1;
    end
  end

  assign requested_file_size =
      mailbox_valid && received[47:32] == requested_slot_id
      ? received[31:0]
      : 32'hFFFF_FFFF;

endmodule
