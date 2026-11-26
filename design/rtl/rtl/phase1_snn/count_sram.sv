// count_sram.sv - behavioural model of one count-memory SRAM bank (blackbox under SYNTHESIS).
import cim_neurohdc_pkg::N_BANK_WORDS;
import cim_neurohdc_pkg::W_BANK_ADDR;
import cim_neurohdc_pkg::W_COUNT;

`ifdef SYNTHESIS
(* blackbox *)
module count_sram (
    input  logic                   clk_i,
    input  logic                   re_i,
    input  logic [W_BANK_ADDR-1:0] ra_i,
    input  logic                   we_i,
    input  logic [W_BANK_ADDR-1:0] wa_i,
    input  logic [   W_COUNT-1:0]  wd_i,
    output logic [   W_COUNT-1:0]  q_o
);
endmodule
`else
module count_sram (
    input  logic                   clk_i,
    input  logic                   re_i,  // read: capture mem[ra_i] on the rising edge
    input  logic [W_BANK_ADDR-1:0] ra_i,
    input  logic                   we_i,  // write: mem[wa_i] <= wd_i on the falling edge
    input  logic [W_BANK_ADDR-1:0] wa_i,
    input  logic [   W_COUNT-1:0]  wd_i,
    output logic [   W_COUNT-1:0]  q_o
);
  logic [W_COUNT-1:0] mem[N_BANK_WORDS];
  logic [W_COUNT-1:0] q_q;
  always_ff @(posedge clk_i) if (re_i) q_q <= mem[ra_i];
  always_ff @(negedge clk_i) if (we_i) mem[wa_i] <= wd_i;
  assign q_o = q_q;
endmodule
`endif
