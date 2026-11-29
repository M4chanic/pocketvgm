/* This file is part of JT12.

 
    JT12 program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    JT12 program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with JT12.  If not, see <http://www.gnu.org/licenses/>.

    Author: Jose Tejada Gomez. Twitter: @topapate
    Version: 1.0
    Date: 27-1-2017 
    
    Each channel can use the full range of the DAC as they do not
    get summed in the real chip.

    Operator data is summed up without adding extra bits. This is
    the case of real YM3438, which was used on Megadrive 2 models.


*/

/* 
 YM2612 had a limiter to prevent overflow
 YM3438 did not
 JT12 always has a limiter enabled
 */

module jt12_acc(
    input               rst,
    input               ym2612,
    input               clk,
    input               clk_en /* synthesis direct_enable */,
    input signed [8:0]  op_result,
    input        [ 1:0] rl,
    input               zero,
    input               s1_enters,
    input               s2_enters,
    input               s3_enters,
    input               s4_enters,
    input               ch6op,
    input   [2:0]       alg,
    input               pcm_en, // only enabled for channel 6
    input   signed [8:0] pcm,
    // combined output
    output reg signed   [11:0]  left,
    output reg signed   [11:0]  right
);

reg sum_en;

always @(*) begin
    case ( alg )
        default: sum_en = s4_enters;
        3'd4: sum_en = s2_enters | s4_enters;
        3'd5,3'd6: sum_en = ~s1_enters;        
        3'd7: sum_en = 1'b1;
    endcase
end

reg pcm_sum;

always @(posedge clk) if(clk_en)
    if( zero ) pcm_sum <= 1'b1;
    else if( ch6op ) pcm_sum <= 1'b0;

wire use_pcm = ch6op && pcm_en;
wire sum_or_pcm = sum_en | use_pcm;
wire left_en = rl[1];
wire right_en= rl[0];
wire signed [8:0] pcm_data = pcm_sum ? pcm : 9'd0;
wire [8:0] acc_input =  use_pcm ? pcm_data : op_result;

// Continuous output
wire signed   [11:0]  pre_left, pre_right;
jt12_single_acc #(.win(9),.wout(12)) u_left(
    .clk        ( clk            ),
    .clk_en     ( clk_en         ),
    .op_result  ( acc_input      ),
    .sum_en     ( sum_or_pcm & left_en ),
    .zero       ( zero           ),
    .snd        ( pre_left       )
);

jt12_single_acc #(.win(9),.wout(12)) u_right(
    .clk        ( clk            ),
    .clk_en     ( clk_en         ),
    .op_result  ( acc_input      ),
    .sum_en     ( sum_or_pcm & right_en ),
    .zero       ( zero           ),
    .snd        ( pre_right      )
);

wire signed [11:0] ym_left, ym_right;
jt12_ym2612_acc u_ym2612(
    .rst         ( rst                      ),
    .clk         ( clk                      ),
    .clk_en      ( clk_en                   ),
    .op_result   ( acc_input                ),
    .sum_left    ( sum_or_pcm & left_en     ),
    .sum_right   ( sum_or_pcm & right_en    ),
    .channel_end ( s2_enters                ),
    .zero        ( zero                     ),
    .left        ( ym_left                  ),
    .right       ( ym_right                 )
);

wire signed [11:0] select_left  = ym2612 ? ym_left  : pre_left;
wire signed [11:0] select_right = ym2612 ? ym_right : pre_right;

// Output can be amplied by 8/6=1.33 to use full range
// an easy alternative is to add 1/4th and get 1.25 amplification
always @(posedge clk) if(clk_en) begin
    left  <= select_left  + { {2{select_left [11]}}, select_left [11:2] };
    right <= select_right + { {2{select_right[11]}}, select_right[11:2] };
end

endmodule

// YM2612 мультиплексирует один 9-битный DAC между каналами. На переходе
// через ноль он добавляет 4 к неотрицательному каналу и вычитает 3 из
// отрицательного. Это делается до суммирования, а не на готовом стерео.
module jt12_ym2612_acc(
    input                     rst,
    input                     clk,
    input                     clk_en,
    input signed [8:0]        op_result,
    input                     sum_left,
    input                     sum_right,
    input                     channel_end,
    input                     zero,
    output reg signed [11:0]  left,
    output reg signed [11:0]  right
);

reg signed [11:0] ch_left = 0, ch_right = 0;
reg signed [11:0] sum_left_acc = 0, sum_right_acc = 0;
wire signed [11:0] in_left = sum_left ? {{3{op_result[8]}}, op_result} : 12'sd0;
wire signed [11:0] in_right = sum_right ? {{3{op_result[8]}}, op_result} : 12'sd0;
wire signed [11:0] full_left = ch_left + in_left;
wire signed [11:0] full_right = ch_right + in_right;

function automatic signed [11:0] dac(input signed [11:0] value);
    reg signed [8:0] quantized;
    begin
        quantized = value > 255 ? 9'sd255 : value < -256 ? 9'sh100 : value[8:0];
        dac = {{3{quantized[8]}}, quantized} + (quantized[8] ? -12'sd3 : 12'sd4);
    end
endfunction

wire signed [12:0] last_left = {sum_left_acc[11], sum_left_acc} + dac(full_left);
wire signed [12:0] last_right = {sum_right_acc[11], sum_right_acc} + dac(full_right);

always @(posedge clk) begin
    if (rst) begin
        ch_left <= 0;
        ch_right <= 0;
        sum_left_acc <= 0;
        sum_right_acc <= 0;
        left <= 0;
        right <= 0;
    end else if (clk_en) begin
        if (channel_end) begin
            ch_left <= 0;
            ch_right <= 0;
            if (zero) begin
                left <= last_left[11:0];
                right <= last_right[11:0];
                sum_left_acc <= 0;
                sum_right_acc <= 0;
            end else begin
                sum_left_acc <= sum_left_acc + dac(full_left);
                sum_right_acc <= sum_right_acc + dac(full_right);
            end
        end else begin
            ch_left <= full_left;
            ch_right <= full_right;
        end
    end
end

endmodule
