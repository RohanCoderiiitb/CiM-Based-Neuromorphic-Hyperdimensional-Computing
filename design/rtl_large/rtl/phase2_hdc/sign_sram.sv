// sign_sram.sv - behavioural model of the factorized class sign-table SRAM (blackbox under SYNTHESIS).
import hdc_pkg::*;

`ifdef SYNTHESIS
(* blackbox *)
module sign_sram #(
    parameter int W = N_CLASSES_DEFAULT  // a black box in synthesis
) (
    input  logic         clk_i,
    input  logic         we_i,
    input  logic         re_i,
    input  logic [6:0]   a_i,
    input  logic [W-1:0] d_i,
    output logic [W-1:0] q_o
);
endmodule
`else
module sign_sram #(
    parameter int W = N_CLASSES_DEFAULT  // a black box in synthesis
) (
    input  logic         clk_i,
    input  logic         we_i,
    input  logic         re_i,
    input  logic [6:0]   a_i,
    input  logic [W-1:0] d_i,
    output logic [W-1:0] q_o
);
  logic [W-1:0] mem[128];
  logic [W-1:0] q_q;
  always_ff @(posedge clk_i) begin
    if (we_i) mem[a_i] <= d_i;
    if (re_i) q_q <= mem[a_i];
  end
  assign q_o = q_q;
endmodule
`endif
