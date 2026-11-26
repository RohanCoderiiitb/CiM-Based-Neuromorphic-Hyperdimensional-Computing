// cim_macro.sv - behavioural model of the ReRAM crossbar: input bits in, exact match counts out.
import cim_neurohdc_pkg::N_INPUTS;
import cim_neurohdc_pkg::N_NEURONS;
import cim_neurohdc_pkg::N_WCOLS;
import cim_neurohdc_pkg::N_PARALLEL_COLS_DEFAULT;
import cim_neurohdc_pkg::S_ROWS;
import cim_neurohdc_pkg::W_BAND;
import cim_neurohdc_pkg::W_RB;
import cim_neurohdc_pkg::ROWS_PER_GROUP_DEFAULT;
import cim_neurohdc_pkg::W_ADDR;
import cim_neurohdc_pkg::W_MACRO_IDX;
import cim_neurohdc_pkg::W_WEIGHT;
import cim_neurohdc_pkg::W_WL_WORD;

`ifdef SYNTHESIS
(* blackbox *)
module cim_macro #(
    parameter int ROWS_PER_GROUP = ROWS_PER_GROUP_DEFAULT,
    parameter int N_PARALLEL_COLS = N_PARALLEL_COLS_DEFAULT,
    localparam int W_M = $clog2(ROWS_PER_GROUP + 1),
    localparam int W_G = $clog2(N_INPUTS / ROWS_PER_GROUP),
    localparam int W_PASS = (N_WCOLS / N_PARALLEL_COLS > 1) ? $clog2(N_WCOLS / N_PARALLEL_COLS) : 1
) (
    input  logic                       clk_i,
    input  logic                       rst_n_i,
    input  logic                       wr_en_i,
    input  logic [W_MACRO_IDX-1:0]     wr_macro_i,
    input  logic [     W_ADDR-1:0]     wr_addr_i,
    input  logic [  W_WL_WORD-1:0]     wr_data_i,
    input  logic                       rd_valid_i,
    input  logic [S_ROWS-1:0]          rd_rv_i,  // which of the S_ROWS row slots are driven
    input  logic [S_ROWS*W_RB-1:0]     rd_rows_i,  // row index of every slot inside the band
    input  logic [W_BAND-1:0]          rd_band_i,  // position band of the rows
    input  logic [    W_PASS-1:0]      rd_pass_i,
    output logic                       m_valid_o,
    output logic [N_PARALLEL_COLS*W_M-1:0] m_o
);
endmodule
`else
module cim_macro #(
    parameter int ROWS_PER_GROUP = ROWS_PER_GROUP_DEFAULT,
    parameter int N_PARALLEL_COLS = N_PARALLEL_COLS_DEFAULT,
    localparam int W_M = $clog2(ROWS_PER_GROUP + 1),
    localparam int W_G = $clog2(N_INPUTS / ROWS_PER_GROUP),
    localparam int W_PASS = (N_WCOLS / N_PARALLEL_COLS > 1) ? $clog2(N_WCOLS / N_PARALLEL_COLS) : 1
) (
    input  logic                       clk_i,
    input  logic                       rst_n_i,
    // weight write port (weight_load)
    input  logic                       wr_en_i,
    input  logic [W_MACRO_IDX-1:0]     wr_macro_i,
    input  logic [     W_ADDR-1:0]     wr_addr_i,
    input  logic [  W_WL_WORD-1:0]     wr_data_i,
    // read: one (bit-plane, group) of the count memory
    input  logic                       rd_valid_i,
    input  logic [S_ROWS-1:0]          rd_rv_i,  // which of the S_ROWS row slots are driven
    input  logic [S_ROWS*W_RB-1:0]     rd_rows_i,  // row index of every slot inside the band
    input  logic [W_BAND-1:0]          rd_band_i,  // position band of the rows
    input  logic [    W_PASS-1:0]      rd_pass_i,  // sensing pass
    output logic                       m_valid_o,
    output logic [N_PARALLEL_COLS*W_M-1:0] m_o
);
  logic [N_WCOLS-1:0] w_q[N_INPUTS];
  localparam int PN = N_PARALLEL_COLS / W_WEIGHT;  // neurons sensed per pass
  logic [N_PARALLEL_COLS*W_M-1:0] m_d;

  int idx_t;
  logic [N_WCOLS-1:0] row_w_t;

  always_comb begin
    m_d     = '0;
    row_w_t = '0;
    idx_t   = 0;
    for (int r = 0; r < S_ROWS; r++) begin
      idx_t   = int'(rd_band_i) * (N_INPUTS >> W_BAND) + int'(rd_rows_i[r*W_RB+:W_RB]);
      row_w_t = '0;
      if (idx_t < N_INPUTS && rd_valid_i && rd_rv_i[r]) begin
        row_w_t = w_q[idx_t];
        for (int l = 0; l < PN; l++)
        for (int q = 0; q < W_WEIGHT; q++)
        if (int'(rd_pass_i) * PN + l < N_NEURONS && row_w_t[(int'(rd_pass_i)*PN+l)*W_WEIGHT+q]) m_d[(l*W_WEIGHT+q)*W_M+:W_M] = m_d[(l*W_WEIGHT+q)*W_M+:W_M] + W_M'(1);
      end
    end
  end

  always_ff @(posedge clk_i) begin
    if (wr_en_i) w_q[wr_addr_i][int'(wr_macro_i)*W_WL_WORD+:W_WL_WORD] <= wr_data_i;
    m_valid_o <= rst_n_i && rd_valid_i;
    if (rd_valid_i) m_o <= m_d;
  end
endmodule
`endif
