// clk_gate.sv - latch-based clock gate (ICG structure).
module clk_gate (
    input  logic clk_i,
    input  logic en_i,
    output logic gclk_o
);
  logic en_l;
  always_latch if (!clk_i) en_l = en_i;
  assign gclk_o = clk_i & en_l;
endmodule
