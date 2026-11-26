// hdc_class_array.sv - behavioural model of the class-hypervector CIM array (packed AND-popcount reads).
import hdc_pkg::N_SPK;
import hdc_pkg::W_AGREE;
import hdc_pkg::N_CLASSES_DEFAULT;

`ifdef SYNTHESIS
(* blackbox *)
module hdc_class_array #(
    parameter int N_CLASSES = N_CLASSES_DEFAULT,  // a black box in synthesis
    parameter bit FACTORIZED = 1'b1,
    parameter bit PACKED = 1'b0  // unfactorized only
) (
    input  logic                       clk_i,
    input  logic                       rst_n_i,
    input  logic                       cm_we_i,
    input  logic [                6:0] cm_addr_i,
    input  logic [N_CLASSES*N_SPK-1:0]    cm_data_i,
    input  logic                       rd_valid_i,
    input  logic [                6:0] rd_addr_i,
    input  logic [N_SPK-1:0]          rd_rows_i,
    output logic                       rd_valid_o,
    output logic [N_CLASSES*W_AGREE-1:0]     q_o,
    output logic [N_CLASSES*N_SPK-1:0]    slice_o
);
endmodule
`else
module hdc_class_array #(
    parameter int N_CLASSES = N_CLASSES_DEFAULT,  // a black box in synthesis
    parameter bit FACTORIZED = 1'b1,
    parameter bit PACKED = 1'b0  // unfactorized only
) (
    input  logic                       clk_i,
    input  logic                       rst_n_i,
    input  logic                       cm_we_i,
    input  logic [                6:0] cm_addr_i,
    input  logic [N_CLASSES*N_SPK-1:0]    cm_data_i,
    input  logic                       rd_valid_i,
    input  logic [                6:0] rd_addr_i,
    input  logic [N_SPK-1:0]          rd_rows_i,
    output logic                       rd_valid_o,
    output logic [N_CLASSES*W_AGREE-1:0]     q_o,
    output logic [N_CLASSES*N_SPK-1:0]    slice_o
);
  logic [N_CLASSES*N_SPK-1:0] mem_q[128];  // [20 rows x N columns] per address
  logic [N_CLASSES*W_AGREE-1:0] q_d;
  logic [N_CLASSES*N_SPK-1:0] slice_d;
  logic [N_SPK-1:0] word_t;
  int cnt_t;

  always_comb begin
    q_d     = '0;
    slice_d = '0;
    word_t  = '0;
    cnt_t   = 0;
    if (rd_valid_i) begin
      if (FACTORIZED || PACKED) begin
        for (int i = 0; i < N_CLASSES; i++) begin
          word_t = mem_q[FACTORIZED ? 7'd0 : rd_addr_i][i*N_SPK+:N_SPK] & rd_rows_i;
          cnt_t  = 0;
          for (int j = 0; j < N_SPK; j++) cnt_t = cnt_t + int'(word_t[j]);
          q_d[i*W_AGREE+:W_AGREE] = W_AGREE'(cnt_t);
        end
      end else begin
        slice_d = mem_q[rd_addr_i];
      end
    end
  end

  always_ff @(posedge clk_i) begin
    if (cm_we_i) mem_q[cm_addr_i] <= cm_data_i;
    rd_valid_o <= rst_n_i && rd_valid_i;
    q_o        <= q_d;
    slice_o    <= slice_d;
  end
endmodule
`endif
