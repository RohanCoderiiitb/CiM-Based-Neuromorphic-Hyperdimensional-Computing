// shift_accum.sv - turns crossbar match counts into each read's signed contribution to the neurons.
import cim_neurohdc_pkg::N_NEURONS;
import cim_neurohdc_pkg::N_PARALLEL_COLS_DEFAULT;
import cim_neurohdc_pkg::N_WCOLS;
import cim_neurohdc_pkg::ROWS_PER_GROUP_DEFAULT;
import cim_neurohdc_pkg::SIGN_PLANE;
import cim_neurohdc_pkg::SA_PIPE;
import cim_neurohdc_pkg::S_ROWS;
import cim_neurohdc_pkg::W_BIT_IDX;
import cim_neurohdc_pkg::W_WEIGHT;
import cim_neurohdc_pkg::W_V;

module shift_accum #(
    parameter int ROWS_PER_GROUP = ROWS_PER_GROUP_DEFAULT,
    parameter int N_PARALLEL_COLS = N_PARALLEL_COLS_DEFAULT,
    localparam int W_M = $clog2(ROWS_PER_GROUP + 1),
    localparam int W_PASS = (N_WCOLS / N_PARALLEL_COLS > 1) ? $clog2(N_WCOLS / N_PARALLEL_COLS) : 1
) (
    input  logic                         clk_i,
    input  logic                         rst_n_i,
    // issue side
    input  logic                         iss_valid_i,
    input  logic [      W_BIT_IDX-1:0]   iss_b_i,
    input  logic [   W_PASS-1:0]         iss_pass_i,
    input  logic [S_ROWS-1:0]            iss_bits_i,  // the row slots driven (assertions only)
    // result side (cim_macro)
    input  logic                         m_valid_i,
    input  logic [N_PARALLEL_COLS*W_M-1:0] m_i,
    // outputs
    output logic                         d_valid_o,  // d_o holds the contribution of a read
    output logic [   W_PASS-1:0]         d_pass_o,  // pass of that read
    output logic [(N_PARALLEL_COLS/W_WEIGHT)*W_V-1:0] d_o,  // signed contribution to X[pass*PN + l]
    output logic                         assert_fail_o
);
  localparam int PN = N_PARALLEL_COLS / W_WEIGHT;  // neurons per pass
  localparam int W_INNER = W_M + W_WEIGHT;  // sum_k +-2^k m lies in [-128 g, 127 g]

  logic                 t_valid_q;
  logic [W_BIT_IDX-1:0] t_b_q;
  logic [W_PASS-1:0] t_pass_q;
  logic [S_ROWS-1:0] t_bits_q;

  always_ff @(posedge clk_i) begin
    if (!rst_n_i) begin
      t_valid_q <= 1'b0;
      t_b_q     <= '0;
      t_pass_q  <= '0;
      t_bits_q  <= '0;
    end else begin
      t_valid_q <= iss_valid_i;
      if (iss_valid_i) begin
        t_b_q    <= iss_b_i;
        t_pass_q <= iss_pass_i;
        t_bits_q <= iss_bits_i;
      end
    end
  end

  // The result holds PL weight bit-planes per neuron (columns j*PL + q = plane pass*PL + q)
  logic signed [W_INNER-1:0] inner[PN];
  logic signed [W_V-1:0] d[PN];
  always_comb begin
    for (int l = 0; l < PN; l++) begin
      inner[l] = '0;
      for (int q = 0; q < W_WEIGHT; q++) begin
        if (q == W_WEIGHT - 1) inner[l] = inner[l] - (W_INNER'(m_i[(l*W_WEIGHT+q)*W_M+:W_M]) << q);  // plane 7, the int8 sign plane, counts negatively
        else inner[l] = inner[l] + (W_INNER'(m_i[(l*W_WEIGHT+q)*W_M+:W_M]) << q);
      end
      d[l] = W_V'(inner[l]) <<< int'(t_b_q);  // W_V'() of a signed value sign-extends
    end
  end
  if (SA_PIPE != 0) begin : g_pipe
    // SA_PIPE (the large chip)
    logic              dv_q;
    logic [W_PASS-1:0] dp_q;
    logic [W_V-1:0]    dd_q[PN];
    always_ff @(posedge clk_i) begin
      if (!rst_n_i) dv_q <= 1'b0;
      else dv_q <= m_valid_i;
      if (m_valid_i) begin
        dp_q <= t_pass_q;
        for (int l = 0; l < PN; l++) dd_q[l] <= d[l];
      end
    end
    assign d_valid_o = dv_q;
    assign d_pass_o  = dp_q;
    for (genvar l = 0; l < PN; l++) begin : g_d
      assign d_o[l*W_V+:W_V] = dd_q[l];
    end
  end else begin : g_direct
    assign d_valid_o = m_valid_i;
    assign d_pass_o  = t_pass_q;
    for (genvar l = 0; l < PN; l++) begin : g_d
      assign d_o[l*W_V+:W_V] = d[l];
    end
  end

  // assertions
  logic fail_q;
  assign assert_fail_o = fail_q;
`ifndef SYNTHESIS
  function automatic int popc(input logic [S_ROWS-1:0] v);
    int n;
    n = 0;
    for (int i = 0; i < S_ROWS; i++) n += int'(v[i]);
    return n;
  endfunction
  always_ff @(posedge clk_i) begin
    if (!rst_n_i) fail_q <= 1'b0;
    else begin
      if (m_valid_i != t_valid_q) begin
        $display("[ASSERT FAIL] %m: result valid %0b does not line up with the issue tag %0b", m_valid_i, t_valid_q);
        fail_q <= 1'b1;
      end
      if (m_valid_i) begin
        for (int l = 0; l < PN; l++)
        for (int k = 0; k < W_WEIGHT; k++)
          if (int'(m_i[(l*W_WEIGHT+k)*W_M+:W_M]) > popc(t_bits_q)) begin
            $display("[ASSERT FAIL] %m: match count m[%0d][%0d]=%0d outside 0..a=%0d", l, k, m_i[(l*W_WEIGHT+k)*W_M+:W_M], popc(t_bits_q));
            fail_q <= 1'b1;
          end
      end
    end
  end
`else
  assign fail_q = 1'b0;
`endif
endmodule
