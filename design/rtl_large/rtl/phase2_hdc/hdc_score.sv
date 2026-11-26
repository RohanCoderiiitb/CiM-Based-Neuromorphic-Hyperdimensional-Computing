// hdc_score.sv - per-class agree-count datapaths (combinational).
import hdc_pkg::N_SPK;
import hdc_pkg::W_AGREE;
import hdc_pkg::N_CLASSES_DEFAULT;

module hdc_score #(
    parameter int N_CLASSES = N_CLASSES_DEFAULT,
    parameter bit FACTORIZED = 1'b1,
    parameter bit PACKED = 1'b0
) (
    input  logic [N_SPK-1:0]         s_i,  // spike vector
    input  logic [W_AGREE-1:0]       spop_i,  // |S| (factorized, or unfactorized PACKED)
    input  logic [N_CLASSES*W_AGREE-1:0] q_i,  // factorized: AND-popcount per class from the array
    input  logic [N_CLASSES*N_SPK-1:0] slice_i,  // unfactorized
    input  logic [N_CLASSES-1:0]      sign_i,  // factorized: b_i[t]
    input  logic [N_CLASSES*W_AGREE-1:0] bias_i,  // factorized: ||a_i||_1
    output logic [N_CLASSES*W_AGREE-1:0] agree_o
);
  for (genvar i = 0; i < N_CLASSES; i++) begin : g_class
    if (FACTORIZED) begin : g_fact
      localparam int WP = W_AGREE + 3;
      logic [WP-1:0] p;  // 0..N_SPK (asserted in hdc_query)
      assign p = WP'(N_SPK) - {3'b0, spop_i} - {3'b0, bias_i[i*W_AGREE+:W_AGREE]} + WP'(2) * {3'b0, q_i[i*W_AGREE+:W_AGREE]};
      assign agree_o[i*W_AGREE+:W_AGREE] = sign_i[i] ? p[W_AGREE-1:0] : (W_AGREE'(N_SPK) - p[W_AGREE-1:0]);
      logic unused_f;
      assign unused_f = &{1'b0, p[WP-1:W_AGREE], s_i, slice_i};
    end else if (PACKED) begin : g_unf_pk
      localparam int WP = W_AGREE + 3;
      logic [WP-1:0] p;  // = the XNOR popcount of S with C_i,t, 0..N_SPK
      assign p = WP'(N_SPK) - {3'b0, spop_i} - {3'b0, bias_i[i*W_AGREE+:W_AGREE]} + WP'(2) * {3'b0, q_i[i*W_AGREE+:W_AGREE]};
      assign agree_o[i*W_AGREE+:W_AGREE] = p[W_AGREE-1:0];
      logic unused_p;
      assign unused_p = &{1'b0, p[WP-1:W_AGREE], s_i, slice_i, sign_i};
    end else begin : g_unf
      logic [W_AGREE-1:0] pc;
      popcount #(
          .N(N_SPK)
      ) u_pc (
          .bits_i (~(s_i ^ slice_i[i*N_SPK+:N_SPK])),
          .count_o(pc)
      );
      assign agree_o[i*W_AGREE+:W_AGREE] = pc;
      logic unused_u;
      assign unused_u = &{1'b0, spop_i, q_i, sign_i, bias_i};
    end
  end
endmodule
