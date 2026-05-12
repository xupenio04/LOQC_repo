`timescale 1ns / 1ps

module state_collapse #(parameter NUM_QUBITS = 1) (
    input  wire [15:0]           state_in  [0:2**NUM_QUBITS-1],
    input  wire [NUM_QUBITS-1:0] qubit_index,
    input  wire                  measurement_result,
    output wire [15:0]           state_out_normalized [0:2**NUM_QUBITS-1]  // ✅ wire
);

    localparam N_STATES = 2**NUM_QUBITS;

    wire [15:0] state_out[0:N_STATES-1];  

    genvar i;
    generate
        for (i = 0; i < N_STATES; i = i + 1) begin : gen_collapse

            wire bit_val;
            assign bit_val = (i >> qubit_index) & 1'b1;

            assign state_out[i] = (bit_val == measurement_result)
                                  ? state_in[i]
                                  : 16'h0000;
        end
    endgenerate

    normalized_state #(.NUM_QUBITS(NUM_QUBITS)) norm_inst (
        .state_in  (state_out),
        .state_out (state_out_normalized),
        .norm_out  ()  // ignoramos a norma para este módulo
    );

endmodule

module normalized_state #(parameter NUM_QUBITS = 1) (
    input  wire [15:0] state_in  [0:2**NUM_QUBITS-1],
    output wire [15:0] state_out [0:2**NUM_QUBITS-1],
    output wire [15:0] norm_out
);

    localparam N_STATES = 2**NUM_QUBITS;

    // ✅ 16 bits por estado: máx = 127²+127² = 32258, cabe em 16 bits
    wire [15:0] norm_sq [0:N_STATES-1];

    genvar i;
    generate
        for (i = 0; i < N_STATES; i = i + 1) begin : gen_norm
            norm_complex norm_inst (
                .real_in      (state_in[i][15:8]),
                .imag_in      (state_in[i][7:0]),
                .norm_squared (norm_sq[i])
            );
        end
    endgenerate

    // ✅ Soma em árvore explícita com largura suficiente
    // Máx por estado = 32258; N_STATES estados → precisa de log2(N_STATES)+16 bits
    // Para NUM_QUBITS <= 8 (256 estados): 16 + 8 = 24 bits é seguro
    // Usamos 32 bits para folga
    wire [31:0] norm_sum;
    wire [31:0] norm_sq_ext [0:N_STATES-1];

    genvar j;
    generate
        for (j = 0; j < N_STATES; j = j + 1) begin : gen_ext
            assign norm_sq_ext[j] = {16'b0, norm_sq[j]};  // zero-extend
        end
    endgenerate

    // Soma sequencial com wires intermediários (sem múltiplos drivers)
    wire [31:0] partial_sum [0:N_STATES];
    assign partial_sum[0] = 32'b0;

    genvar j2;
    generate
        for (j2 = 0; j2 < N_STATES; j2 = j2 + 1) begin : gen_sum
            assign partial_sum[j2+1] = partial_sum[j2] + norm_sq_ext[j2];
        end
    endgenerate

    assign norm_sum = partial_sum[N_STATES];

    // ✅ sqrt com WIDTH=32, root=32 bits
    wire [31:0] norm_root;

    sqrt_int_comb #(.WIDTH(32)) sqrt_inst (
        .rad  (norm_sum),
        .root (norm_root),
        .rem  ()
    );

    // ✅ norm_out: 16 bits são suficientes (raiz de no máx ~32258*256 ≈ 2^22 → raiz ≤ 2^11)
    assign norm_out = norm_root[15:0];

    // ✅ Normalização de cada estado
    genvar k;
    generate
        for (k = 0; k < N_STATES; k = k + 1) begin : gen_states

            wire signed [15:0] real_scaled;
            wire signed [15:0] imag_scaled;

            assign real_scaled = {{8{state_in[k][15]}}, state_in[k][15:8]} <<< 7;
            assign imag_scaled = {{8{state_in[k][7]}},  state_in[k][7:0]}  <<< 7;

            wire signed [15:0] real_div;
            wire signed [15:0] imag_div;

            assign real_div = (norm_root != 0)
                              ? (real_scaled / $signed({1'b0, norm_root[15:0]}))
                              : 16'sd0;
            assign imag_div = (norm_root != 0)
                              ? (imag_scaled / $signed({1'b0, norm_root[15:0]}))
                              : 16'sd0;

            // Saturação para [-128, 127]
            assign state_out[k][15:8] = (real_div >  127) ?  8'sd127 :
                                        (real_div < -128) ? -8'sd128 :
                                        real_div[7:0];

            assign state_out[k][7:0]  = (imag_div >  127) ?  8'sd127 :
                                        (imag_div < -128) ? -8'sd128 :
                                        imag_div[7:0];
        end
    endgenerate

endmodule

module norm_complex(
    input signed [7:0] real_in,
    input signed [7:0] imag_in,
    output reg [15:0] norm_squared
);


    wire signed [15:0] mult;

   assign mult =
    (real_in == 8'b00000000 && imag_in == 8'b00000000) ? 16'b0 :
    (real_in == 8'b00000000 && imag_in != 8'b00000000 && imag_in[7]==1'b0) ? {{1'b0, imag_in}*{8'b0, imag_in}} :
    ((real_in == 8'b00000000 && imag_in != 8'b00000000 && imag_in[7]==1'b1)) ? {{1'b0, ~imag_in + 1'b1}*{8'b0, ~imag_in + 1'b1}} :
    (real_in != 8'b00000000 && imag_in == 8'b00000000 && real_in[7]==1'b0) ? {{1'b0, real_in}*{8'b0, real_in}}  :
    ((real_in != 8'b00000000 && imag_in == 8'b00000000 && real_in[7]==1'b1)) ? {{1'b0, ~real_in + 1'b1}*{8'b0, ~real_in + 1'b1}}  :
    (real_in[7] == 1'b0 && imag_in[7] == 1'b1) ? (({8'b0, real_in}*{8'b0, real_in}) + ({8'b0, ~imag_in + 1'b1}*{8'b0, ~imag_in + 1'b1})) :
    (real_in[7] == 1'b1 && imag_in[7] == 1'b0) ? (({8'b0, ~real_in + 1'b1}*{8'b0, ~real_in + 1'b1}) + ({8'b0, imag_in}*{8'b0, imag_in}))  :
    (real_in[7] == 1'b1 && imag_in[7] == 1'b1) ? (({8'b0, ~real_in + 1'b1}*{8'b0, ~real_in + 1'b1}) + ({8'b0, ~imag_in + 1'b1}*{8'b0, ~imag_in + 1'b1}))  :
    (({8'b0, real_in}*{8'b0, real_in}) + ({8'b0, imag_in}*{8'b0, imag_in})) ;


    assign norm_squared = mult ;

endmodule


module floor 
(
    input signed [15:0] in,
    output signed [7:0] out
);
    localparam SHIFT_BITS = 8;
    assign out = in >>> SHIFT_BITS;


endmodule

module ceil
(
    input signed [15:0] in,
    output signed [7:0] out
    );
    
    localparam SHIFT_BITS = 8;
    assign out = (in >>> SHIFT_BITS) + ((in & ((1 << SHIFT_BITS) - 1)) != 0 ? 1 : 0);

endmodule


module round (
    input signed [15:0] in,
    output signed [7:0] out
);

    localparam SHIFT_BITS = 8;
    wire signed [7:0] floor_out;
    wire signed [7:0] ceil_out;

    floor floor_inst (
        .in(in),
        .out(floor_out)
    );

    ceil ceil_inst (
        .in(in),
        .out(ceil_out)
    );

    assign out = (in & ((1 << SHIFT_BITS) - 1)) >= (1 << (SHIFT_BITS - 1)) ? ceil_out : floor_out;

endmodule

// ============================================================
// 16-bit integer square root – versão COMBINACIONAL
// (non-restoring algorithm, todas as iterações em paralelo)
// ============================================================
module sqrt_int_comb #(parameter WIDTH = 16) (
    input  wire [WIDTH-1:0] rad,   // radicando
    output wire [WIDTH-1:0] root,  // raiz inteira
    output wire [WIDTH-1:0] rem    // resto
);

    localparam ITER = WIDTH >> 1;  // 8 iterações para WIDTH=16

    // Arrays de sinais intermediários: um elemento por estágio
    // Índice 0 = estado inicial, índice k = após a k-ésima iteração
    wire [WIDTH+1:0] ac   [0:ITER];
    wire [WIDTH-1:0] x    [0:ITER];
    wire [WIDTH-1:0] q    [0:ITER];

    // Estado inicial (equivale ao bloco "start" do FSM)
    assign ac[0] = {(WIDTH+2){1'b0}};
    assign x [0] = rad;          // radicando entra por aqui
    assign q [0] = {WIDTH{1'b0}};

    // Gera ITER estágios combinacionais encadeados
    genvar k;
    generate
        for (k = 0; k < ITER; k = k + 1) begin : stage

            // Prepara o acumulador: desloca 2 bits do radicando para ac
            // (equivale a {ac, x} << 2 do código original)
            wire [WIDTH+1:0] ac_shifted;
            wire [WIDTH-1:0] x_shifted;

            assign {ac_shifted, x_shifted} = {ac[k][WIDTH-1:0], x[k], 2'b00};

            // Tentativa de subtração: ac_shifted - {q, 2'b01}
            wire [WIDTH+1:0] test_res;
            assign test_res = ac_shifted - {q[k], 2'b01};

            // Decide com base no bit de sinal da subtração
            assign ac[k+1] = test_res[WIDTH+1]          // underflow?
                             ? ac_shifted                 // sim → restaura
                             : test_res;                  // não → aceita

            assign q [k+1] = test_res[WIDTH+1]
                             ? {q[k][WIDTH-2:0], 1'b0}   // shift + 0
                             : {q[k][WIDTH-2:0], 1'b1};  // shift + 1

            // x continua sendo deslocado a cada estágio
            assign x [k+1] = x_shifted;
        end
    endgenerate

    // Saídas: resultado do último estágio
    assign root = q [ITER];
    assign rem  = ac[ITER][WIDTH-1:2];  // bits superiores do acumulador final

endmodule
