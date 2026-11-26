// hdc_pkg.sv - HDC, exit and integration parameters.
package hdc_pkg;

  // ------------------------------------------------------------------ algorithm / widths
  localparam int N_CLASSES_DEFAULT = 24;  /* LARGE override */  // [P0] DVS-Gesture classes 0..9
  localparam int N_CLASSES_MAX = 24;  // [D] README Phase 4
  localparam int W_CLASS = 5;  // [D] class index
  localparam int N_SPK = 40;  /* LARGE override */  // [S] bits of one timestep's spike vector
  localparam int T_HDC = 100;  // = cim_neurohdc_pkg::N_TIMESTEPS (checked likewise)
  localparam int W_AGREE = $clog2(N_SPK + 1);  // [P0] XNOR-popcount of one timestep's N_SPK bits
  localparam int W_SCORE = $clog2(T_HDC * N_SPK + 1);  // [P0] prefix score 0..T*n (11 bits for 2000)
  localparam int W_THETA = 12;  // [P0] margin threshold register
  localparam int THETA_NEVER = (1 << W_THETA) - 1;  // [P0] 4095 > any margin (<= 2000)
  localparam int W_BIAS = W_AGREE;  // [P0] per-class ||a_i||_1, 0..N_SPK

  // class image port (static, like weight_load for the SNN array)
  localparam int W_CM_SEL = 2;
  localparam int CM_SEL_ARRAY = 0;  // [D] unfactorized
  localparam int CM_SEL_SIGN = 1;  // [D] factorized
  localparam int CM_SEL_BIAS = 2;  // [D] factorized
  localparam int W_TADDR = 7;  // [D] timestep address 0..99

  // top-level configuration bus
  localparam int W_TOP_CFG_ADDR = 7;
  localparam int CFG_THETA = 64;  /* LARGE override */  // = 1 << cim_neurohdc_pkg::W_CFG_ADDR
  localparam int CFG_EXIT_EN = CFG_THETA + 1;  // [D] runtime enable of the early exit

  // build knobs (the four ablation builds are these two parameters)
  localparam bit FACTORIZED_DEFAULT = 1'b1;  // [D] 1: R=1 factorized class HV (20 x N + T x N)
  localparam bit EARLY_EXIT_EN_DEFAULT = 1'b1;  // [D] 1: margin comparator + exit FSM built
  localparam bit CHECK_UNIPOLAR_DEFAULT = 1'b1;  // [D] simulation-only shadow of the unipolar form 2 S.C

  // pipeline [D]
  localparam int TOP2_QUARTERS = 1;  /* LARGE override */  // 1 = large chip: four-quarter first top-2 stage (timing)
  localparam int AGREE_PIPE = 1;  /* LARGE override */  // 1 = large chip: agree counts registered before the accumulate
  localparam int CM_PIPE = 1;  /* LARGE override */  // 1 = large chip: class-image write port registered once
  localparam int QUERY_STAGES = 4;
  // [D] 1 (both chips)
  localparam int CLASS_PACKED = 1;
  localparam int S_CLASS = 5;  // = cim_neurohdc_pkg::S_ROWS (the validated rows per read)
endpackage
