// hdc_query.sv - HDC query stage: scores each timestep's spike vector against every class.
import hdc_pkg::*;

module hdc_query #(
    parameter int N_CLASSES = N_CLASSES_DEFAULT,
    parameter bit FACTORIZED = FACTORIZED_DEFAULT,
    parameter bit CHECK_UNIPOLAR = CHECK_UNIPOLAR_DEFAULT,
    parameter bit INSTRUMENT_EN = 1'b1,
    parameter bit SIGN_SRAM = 1'b1,  // the sign table is an SRAM macro (sign_sram)
    parameter bit CLOCK_GATING = 1'b1  // gate the factorized mapping's static tables
) (
    input  logic                       clk_i,
    input  logic                       rst_n_i,
    input  logic                       clr_i,  // sample start
    // class image
    input  logic                       cm_we_i,
    input  logic [      W_CM_SEL-1:0]  cm_sel_i,
    input  logic [       W_TADDR-1:0]  cm_addr_i,
    input  logic [N_CLASSES*N_SPK-1:0] cm_data_i,
    // spike waist
    input  logic                       spike_valid_i,
    input  logic [N_SPK-1:0]          spike_i,
    input  logic [   W_TADDR-1:0]      tstep_i,
    output logic                       busy_o,
    output logic                       dec_valid_o,
    output logic [   W_TADDR-1:0]      dec_tstep_o,
    output logic [N_CLASSES*W_SCORE-1:0] scores_o,
    output logic [      W_CLASS-1:0]   top1_idx_o,
    output logic [      W_SCORE-1:0]   top1_o,
    output logic [      W_SCORE-1:0]   top2_o,
    // instrumentation (valid with dec_valid_o)
    output logic [W_AGREE-1:0]        rows_gated_o,  // spike-gated row enables of this timestep
    output logic [               31:0] reads_o,  // array reads since clr_i
    output logic                       assert_fail_o
);
  localparam int NTS = N_TIMESTEPS;
  logic [N_SPK-1:0] s_q;
  logic [W_TADDR-1:0] t_q;
  logic v1_q, v3_q, v35_q, v4_q;
  logic acc_v;  // accumulate strobe
  logic [N_CLASSES*W_SCORE-1:0] score_q;
  logic [W_SCORE-1:0] top1_q, top2_q;
  logic [W_CLASS-1:0] idx_q;
  logic [W_AGREE-1:0] spop;

  popcount #(
      .N(N_SPK)
  ) u_spop (
      .bits_i (s_q),
      .count_o(spop)
  );

  // class array
  logic arr_valid_raw, arr_valid, clr_q;
  logic [N_CLASSES*W_AGREE-1:0] arr_q;
  logic [N_CLASSES*N_SPK-1:0] arr_slice;
  localparam bit PK = (CLASS_PACKED != 0);
  logic             rd_strobe;  // an array read this cycle
  logic [N_SPK-1:0] rd_rows;  // its row enables
  logic             last_rd_q;  // the array result of this cycle is the timestep's last read
  logic             iss_q;  // PK: reads being issued
  logic [N_SPK-1:0] rem_q, sel, rem_next;
  logic [N_CLASSES*W_AGREE-1:0] qacc_q, q_tot;
  if (PK) begin : g_pk
    // the lowest S_CLASS set bits of the remaining spike rows
    localparam int WC = $clog2(S_CLASS + 2);
    localparam int NLV = $clog2(N_SPK);
    localparam logic [WC-1:0] CSAT = WC'(S_CLASS + 1);
    logic [WC-1:0] pfx[NLV+1][N_SPK];
    always_comb begin
      for (int j = 0; j < N_SPK; j++) pfx[0][j] = WC'(rem_q[j]);
      for (int l = 0; l < NLV; l++) begin
        for (int j = 0; j < N_SPK; j++) begin
          if (j >= (1 << l)) begin : b_sat
            logic [WC:0] s2;  // one bit wider
            s2 = {1'b0, pfx[l][j]} + {1'b0, pfx[l][j-(1<<l)]};
            pfx[l+1][j] = (s2 > {1'b0, CSAT}) ? CSAT : s2[WC-1:0];
          end else pfx[l+1][j] = pfx[l][j];
        end
      end
      for (int j = 0; j < N_SPK; j++) sel[j] = rem_q[j] && (pfx[NLV][j] <= WC'(S_CLASS));
    end
    assign rem_next  = rem_q & ~sel;
    assign rd_strobe = iss_q;
    assign rd_rows   = sel;
    always_ff @(posedge clk_i) begin
      if (!rst_n_i || clr_i) begin
        iss_q     <= 1'b0;
        rem_q     <= '0;
        last_rd_q <= 1'b0;
        qacc_q    <= '0;
      end else begin
        if (spike_valid_i) begin
          iss_q <= 1'b1;  // at least one read (an empty one when no neuron spiked)
          rem_q <= spike_i;
        end else if (iss_q) begin
          rem_q <= rem_next;
          if (rem_next == '0) iss_q <= 1'b0;
        end
        last_rd_q <= iss_q && (rem_next == '0);
        if (arr_valid_raw) begin
          for (int i = 0; i < N_CLASSES; i++) qacc_q[i*W_AGREE+:W_AGREE] <= last_rd_q ? '0 : qacc_q[i*W_AGREE+:W_AGREE] + arr_q[i*W_AGREE+:W_AGREE];
        end
      end
    end
    for (genvar i = 0; i < N_CLASSES; i++) begin : g_qt
      assign q_tot[i*W_AGREE+:W_AGREE] = qacc_q[i*W_AGREE+:W_AGREE] + arr_q[i*W_AGREE+:W_AGREE];
    end
  end else begin : g_single
    assign rd_strobe = v1_q;
    assign rd_rows   = s_q;
    assign q_tot     = arr_q;
    assign sel       = '0;
    assign rem_next  = '0;
    always_ff @(posedge clk_i) begin
      iss_q     <= 1'b0;
      rem_q     <= '0;
      qacc_q    <= '0;
      last_rd_q <= 1'b1;
    end
  end
  hdc_class_array #(
      .N_CLASSES (N_CLASSES),
      .FACTORIZED(FACTORIZED),
      .PACKED    (PK)
  ) u_array (
      .clk_i     (clk_i),
      .rst_n_i   (rst_n_i),
      .cm_we_i   (cm_we_i && cm_sel_i == W_CM_SEL'(CM_SEL_ARRAY)),
      .cm_addr_i (FACTORIZED ? 7'd0 : cm_addr_i),
      .cm_data_i (cm_data_i),
      .rd_valid_i(rd_strobe),
      .rd_addr_i (t_q),
      .rd_rows_i (rd_rows),
      .rd_valid_o(arr_valid_raw),
      .q_o       (arr_q),
      .slice_o   (arr_slice)
  );

  // clr_i can arrive while a read is still in the array's registered valid (an abort in the middle of a timestep)
  always_ff @(posedge clk_i) clr_q <= rst_n_i && clr_i;
  assign arr_valid = arr_valid_raw && !clr_q && (!PK || last_rd_q);

  // digital side tables of the factorized mapping
  logic [N_CLASSES-1:0] sign_row;
  logic [N_CLASSES*W_AGREE-1:0] bias_flat;
  if (FACTORIZED) begin : g_fact_tables
    logic [N_CLASSES-1:0] sign_q[NTS];
    logic [N_CLASSES*W_AGREE-1:0] bias_q;
    logic sign_we, bias_we, bias_clk_s;
    assign sign_we = cm_we_i && cm_sel_i == W_CM_SEL'(CM_SEL_SIGN);
    assign bias_we = cm_we_i && cm_sel_i == W_CM_SEL'(CM_SEL_BIAS);
    if (SIGN_SRAM) begin : g_sram
      sign_sram #(
          .W(N_CLASSES)
      ) u_sign (
          .clk_i(clk_i),
          .we_i (sign_we),
          .re_i (v1_q),
          .a_i  (sign_we ? cm_addr_i : t_q),
          .d_i  (cm_data_i[N_CLASSES-1:0]),
          .q_o  (sign_row)
      );
      clk_gate u_bias_gate (
          .clk_i (clk_i),
          .en_i  (bias_we),
          .gclk_o(bias_clk_s)
      );
      always_ff @(posedge bias_clk_s) bias_q <= cm_data_i[N_CLASSES*W_AGREE-1:0];
      for (genvar t = 0; t < NTS; t++) begin : g_unused
        assign sign_q[t] = '0;
      end
    end else if (CLOCK_GATING) begin : g_gated
      // static tables, written once per power-up
      logic [NTS-1:0] row_clk;
      logic bias_clk;
      clk_gate_tree #(
          .N     (NTS),
          .LEVELS(2)
      ) u_sign_tree (
          .clk_i (clk_i),
          .clr_i (1'b0),
          .we_i  (sign_we),
          .addr_i(cm_addr_i),
          .gclk_o(row_clk)
      );
      for (genvar t = 0; t < NTS; t++) begin : g_row
        logic [N_CLASSES-1:0] q;  // one register per row
        always_ff @(posedge row_clk[t]) q <= cm_data_i[N_CLASSES-1:0];
        assign sign_q[t] = q;
      end
      clk_gate u_bias_gate (
          .clk_i (clk_i),
          .en_i  (bias_we),
          .gclk_o(bias_clk)
      );
      always_ff @(posedge bias_clk) bias_q <= cm_data_i[N_CLASSES*W_AGREE-1:0];
    end else begin : g_enabled
      for (genvar t = 0; t < NTS; t++) begin : g_row
        logic [N_CLASSES-1:0] q;
        always_ff @(posedge clk_i) if (sign_we && cm_addr_i == W_TADDR'(t)) q <= cm_data_i[N_CLASSES-1:0];
        assign sign_q[t] = q;
      end
      always_ff @(posedge clk_i) if (bias_we) bias_q <= cm_data_i[N_CLASSES*W_AGREE-1:0];
    end
    if (!SIGN_SRAM) begin : g_flop_read
      assign sign_row = sign_q[t_q];
    end
    assign bias_flat = bias_q;
  end else if (PK) begin : g_unf_bias
    // the per-timestep bias table of the unfactorized store read in memory
    logic bias_we;
    assign bias_we = cm_we_i && cm_sel_i == W_CM_SEL'(CM_SEL_BIAS);
    bias_sram #(
        .W(N_CLASSES * W_AGREE)
    ) u_bias (
        .clk_i(clk_i),
        .we_i (bias_we),
        .re_i (v1_q),
        .a_i  (bias_we ? cm_addr_i : t_q),
        .d_i  (cm_data_i[N_CLASSES*W_AGREE-1:0]),
        .q_o  (bias_flat)
    );
    assign sign_row = '0;
  end else begin : g_no_tables
    assign sign_row  = '0;
    assign bias_flat = '0;
  end

  // ------------------------------------------------------------------ scoring datapath of the chosen mapping
  logic [N_CLASSES*W_AGREE-1:0] agree;
  hdc_score #(
      .N_CLASSES (N_CLASSES),
      .FACTORIZED(FACTORIZED),
      .PACKED    (PK)
  ) u_score (
      .s_i    (s_q),
      .spop_i (spop),
      .q_i    (q_tot),
      .slice_i(arr_slice),
      .sign_i (sign_row),
      .bias_i (bias_flat),
      .agree_o(agree)
  );

  // AGREE_PIPE: the agree counts are registered (va_q) and accumulated one cycle later
  logic [N_CLASSES*W_AGREE-1:0] agree_acc;
  logic va_q;
  if (AGREE_PIPE) begin : g_agree_pipe
    logic [N_CLASSES*W_AGREE-1:0] agree_q;
    always_ff @(posedge clk_i) begin
      if (!rst_n_i || clr_i) va_q <= 1'b0;
      else va_q <= arr_valid;
      if (arr_valid) agree_q <= agree;
    end
    assign acc_v     = va_q;
    assign agree_acc = agree_q;
  end else begin : g_agree_comb
    assign va_q      = 1'b0;
    assign acc_v     = arr_valid;
    assign agree_acc = agree;
  end

  // top-2 tournament over the registered scores
  localparam int NH = N_CLASSES / 2;
  logic [W_SCORE-1:0] h_lv1, h_lv2, h_rv1, h_rv2, lv1_q, lv2_q, rv1_q, rv2_q;
  logic [W_CLASS-1:0] h_li, h_ri, li_q, ri_q;
if (TOP2_QUARTERS) begin : g_q4
  localparam int NQ0 = NH / 2, NQ2 = (N_CLASSES - NH) / 2;
  localparam int B1 = NQ0, B2 = NH, B3 = NH + NQ2;
  logic [W_SCORE-1:0] qv1[4], qv2[4], qv1_q[4], qv2_q[4];
  logic [W_CLASS-1:0] qi[4], qi_q[4];
  top2_tree #(.N(NQ0), .W(W_SCORE), .WI(W_CLASS), .BASE(0)) u_q0 (.scores_i(score_q[B1*W_SCORE-1:0]), .v1_o(qv1[0]), .i1_o(qi[0]), .v2_o(qv2[0]));
  top2_tree #(.N(NH - NQ0), .W(W_SCORE), .WI(W_CLASS), .BASE(B1)) u_q1 (.scores_i(score_q[B2*W_SCORE-1:B1*W_SCORE]), .v1_o(qv1[1]), .i1_o(qi[1]), .v2_o(qv2[1]));
  top2_tree #(.N(NQ2), .W(W_SCORE), .WI(W_CLASS), .BASE(B2)) u_q2 (.scores_i(score_q[B3*W_SCORE-1:B2*W_SCORE]), .v1_o(qv1[2]), .i1_o(qi[2]), .v2_o(qv2[2]));
  top2_tree #(.N(N_CLASSES - B3), .W(W_SCORE), .WI(W_CLASS), .BASE(B3)) u_q3 (.scores_i(score_q[N_CLASSES*W_SCORE-1:B3*W_SCORE]), .v1_o(qv1[3]), .i1_o(qi[3]), .v2_o(qv2[3]));
  always_ff @(posedge clk_i) begin
    if (v3_q) begin
      for (int k = 0; k < 4; k++) begin
        qv1_q[k] <= qv1[k];
        qv2_q[k] <= qv2[k];
        qi_q[k]  <= qi[k];
      end
    end
  end
  logic lw0, lw1;
  assign lw0   = (qv1_q[0] >= qv1_q[1]);
  assign lv1_q = lw0 ? qv1_q[0] : qv1_q[1];
  assign li_q  = lw0 ? qi_q[0] : qi_q[1];
  assign lv2_q = lw0 ? ((qv2_q[0] >= qv1_q[1]) ? qv2_q[0] : qv1_q[1]) : ((qv2_q[1] >= qv1_q[0]) ? qv2_q[1] : qv1_q[0]);
  assign lw1   = (qv1_q[2] >= qv1_q[3]);
  assign rv1_q = lw1 ? qv1_q[2] : qv1_q[3];
  assign ri_q  = lw1 ? qi_q[2] : qi_q[3];
  assign rv2_q = lw1 ? ((qv2_q[2] >= qv1_q[3]) ? qv2_q[2] : qv1_q[3]) : ((qv2_q[3] >= qv1_q[2]) ? qv2_q[3] : qv1_q[2]);
  assign {h_lv1, h_lv2, h_rv1, h_rv2, h_li, h_ri} = '0;
end else begin : g_h2
  top2_tree #(
      .N   (NH),
      .W   (W_SCORE),
      .WI  (W_CLASS),
      .BASE(0)
  ) u_top2 (
      .scores_i(score_q[NH*W_SCORE-1:0]),
      .v1_o    (h_lv1),
      .i1_o    (h_li),
      .v2_o    (h_lv2)
  );
  top2_tree #(
      .N   (N_CLASSES - NH),
      .W   (W_SCORE),
      .WI  (W_CLASS),
      .BASE(NH)
  ) u_top2_r (
      .scores_i(score_q[N_CLASSES*W_SCORE-1:NH*W_SCORE]),
      .v1_o    (h_rv1),
      .i1_o    (h_ri),
      .v2_o    (h_rv2)
  );
  always_ff @(posedge clk_i) begin
    if (v3_q) begin
      lv1_q <= h_lv1;
      lv2_q <= h_lv2;
      li_q  <= h_li;
      rv1_q <= h_rv1;
      rv2_q <= h_rv2;
      ri_q  <= h_ri;
    end
  end
end
  logic [W_SCORE-1:0] t_v1, t_v2;
  logic [W_CLASS-1:0] t_i1;
  logic left_wins;
  assign left_wins = (lv1_q >= rv1_q);
  assign t_v1 = left_wins ? lv1_q : rv1_q;
  assign t_i1 = left_wins ? li_q : ri_q;
  assign t_v2 = left_wins ? ((lv2_q >= rv1_q) ? lv2_q : rv1_q) : ((rv2_q >= lv1_q) ? rv2_q : lv1_q);

  logic [31:0] reads_q;
  if (INSTRUMENT_EN) begin : g_instr
    always_ff @(posedge clk_i) begin
      if (!rst_n_i || clr_i) reads_q <= '0;
      else if (rd_strobe) reads_q <= reads_q + 32'd1;
    end
  end else begin : g_no_instr
    assign reads_q = '0;
  end

  always_ff @(posedge clk_i) begin
    if (!rst_n_i || clr_i) begin
      s_q     <= '0;
      t_q     <= '0;
      v1_q    <= 1'b0;
      v3_q    <= 1'b0;
      v35_q   <= 1'b0;
      v4_q    <= 1'b0;
      score_q <= '0;
      top1_q  <= '0;
      top2_q  <= '0;
      idx_q   <= '0;
    end else begin
      v1_q <= spike_valid_i;
      v3_q <= acc_v;
      v35_q <= v3_q;
      v4_q  <= v35_q;
      if (spike_valid_i) begin
        s_q <= spike_i;
        t_q <= tstep_i;
      end
      if (acc_v) begin
        for (int i = 0; i < N_CLASSES; i++) score_q[i*W_SCORE+:W_SCORE] <= score_q[i*W_SCORE+:W_SCORE] + W_SCORE'(agree_acc[i*W_AGREE+:W_AGREE]);
      end
      if (v35_q) begin
        top1_q <= t_v1;
        top2_q <= t_v2;
        idx_q  <= t_i1;
      end
    end
  end

  assign busy_o      = spike_valid_i | v1_q | iss_q | arr_valid_raw | arr_valid | va_q | v3_q | v35_q | v4_q;
  assign dec_valid_o = v4_q;
  assign dec_tstep_o = t_q;
  assign scores_o    = score_q;
  assign top1_idx_o  = idx_q;
  assign top1_o      = top1_q;
  assign top2_o      = top2_q;
  assign rows_gated_o = spop;
  assign reads_o     = reads_q;

  logic unused_ok;
  assign unused_ok = &{1'b0, cm_addr_i[0]};

`ifndef SYNTHESIS
  // simulation-only checks (never present in synthesis, never disabled in a run)
  logic fail_q;
  logic [N_CLASSES*N_SPK-1:0] sh_main[128];  // shadow of the class image
  logic [N_CLASSES-1:0] sh_sign[NTS];
  always_ff @(posedge clk_i) begin
    if (cm_we_i && cm_sel_i == W_CM_SEL'(CM_SEL_ARRAY)) sh_main[FACTORIZED ? 7'd0 : cm_addr_i] <= cm_data_i;
    if (cm_we_i && cm_sel_i == W_CM_SEL'(CM_SEL_SIGN)) sh_sign[cm_addr_i] <= cm_data_i[N_CLASSES-1:0];
  end

  function automatic int pc20(input logic [N_SPK-1:0] v);
    int n;
    n = 0;
    for (int j = 0; j < N_SPK; j++) n = n + int'(v[j]);
    return n;
  endfunction

  // the unipolar form of README Phase 2
  int uni_add[N_CLASSES];
  always_comb begin
    for (int i = 0; i < N_CLASSES; i++) begin
      logic [N_SPK-1:0] cls;
      cls        = FACTORIZED ? ~(sh_main[0][i*N_SPK+:N_SPK] ^ {N_SPK{sh_sign[t_q][i]}}) : sh_main[t_q][i*N_SPK+:N_SPK];
      uni_add[i] = 2 * pc20(cls & s_q) - pc20(cls);
    end
  end

  // argmax (lowest index) of the unipolar prefix
  int uni_q[N_CLASSES];
  int off_q;
  int uni_arg;
  always_comb begin
    int best;
    uni_arg = 0;
    best    = uni_q[0];
    for (int i = 1; i < N_CLASSES; i++) begin
      if (uni_q[i] > best) begin
        best    = uni_q[i];
        uni_arg = i;
      end
    end
  end

  always_ff @(posedge clk_i) begin
    if (!rst_n_i) fail_q <= 1'b0;
    if (!rst_n_i || clr_i) begin
      for (int i = 0; i < N_CLASSES; i++) uni_q[i] <= 0;
      off_q <= 0;
    end else if (arr_valid) begin
      for (int i = 0; i < N_CLASSES; i++) begin
        if (int'(agree[i*W_AGREE+:W_AGREE]) > N_SPK) begin
          $display("[ASSERT FAIL] %m: agree_%0d = %0d outside 0..N_SPK (class image or bias register inconsistent)", i, agree[i*W_AGREE+:W_AGREE]);
          fail_q <= 1'b1;
        end
        if (CHECK_UNIPOLAR) uni_q[i] <= uni_q[i] + uni_add[i];
      end
      if (CHECK_UNIPOLAR) off_q <= off_q + N_SPK - int'(spop);
    end
    // argmax of the unipolar prefix must equal the XNOR leader, and score_i == uni_i + offset EXACTLY
    if (v4_q && CHECK_UNIPOLAR) begin
      if (uni_arg != int'(idx_q)) begin
        $display("[ASSERT FAIL] %m: unipolar argmax %0d != XNOR argmax %0d at timestep %0d", uni_arg, idx_q, t_q);
        fail_q <= 1'b1;
      end
      for (int i = 0; i < N_CLASSES; i++) begin
        if (int'(score_q[i*W_SCORE+:W_SCORE]) != uni_q[i] + off_q) begin
          $display("[ASSERT FAIL] %m: class %0d score %0d != unipolar %0d + offset %0d at timestep %0d", i, score_q[i*W_SCORE+:W_SCORE], uni_q[i], off_q, t_q);
          fail_q <= 1'b1;
        end
      end
    end
    if (spike_valid_i && (v1_q | iss_q | arr_valid_raw | arr_valid | va_q | v3_q | v4_q)) begin
      $display("[ASSERT FAIL] %m: a spike vector arrived while the previous timestep was still being scored (the integration must hold the SNN)");
      fail_q <= 1'b1;
    end
  end
  assign assert_fail_o = fail_q;
`else
  assign assert_fail_o = 1'b0;
`endif
endmodule
