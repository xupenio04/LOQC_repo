`default_nettype none
`timescale 1ns / 1ps


module quantum_pipeline #(parameter NUM_QUBITS = 2)(
    input  wire clk,
    input  wire rst,
    input  wire en,
    input  wire [15:0] state_in [0:2**NUM_QUBITS-1],
    input  wire [NUM_QUBITS-1:0] qubit_index,
    output wire [15:0] state_out [0:2**NUM_QUBITS-1]
);

wire [7:0] random_number;
wire [15:0] prob_zero;
wire [15:0] prob_one;
wire measurement_result;



lfsr #(.LEN(8), .TAPS(8'b10111000)) lfsr_inst (
    .clk(clk),
    .rst(rst),
    .en(en),
    .seed(8'h1),  // valor inicial do LFSR
    .sreg(random_number)          // saída do LFSR (não conectada diretamente aqui)
);

probability_calculator #(.NUM_QUBITS(NUM_QUBITS)) prob_calc_inst (
    .state_in(state_in),
    .qubit_index(qubit_index),
    .prob_zero(prob_zero),
    .prob_one(prob_one)
);

measurement_decision meas_dec_inst (
    .random_number(random_number),  // Conectar à saída do LFSR
    .probability(prob_zero),    // Conectar à saída do probability_calculator
    .measurement_result(measurement_result)
);

state_collapse #(.NUM_QUBITS(NUM_QUBITS)) collapse_inst (
    .state_in(state_in),
    .qubit_index(qubit_index),
    .measurement_result(measurement_result),
    .state_out_normalized(state_out)
);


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


module lfsr #(
    parameter LEN=8,                   // shift register length
    parameter TAPS=8'b10111000         // XOR taps
    ) (
    input  wire clk,                   // clock
    input  wire rst,                   // reset
    input  wire en,                    // enable
    input  wire [LEN-1:0] seed,        // seed (uses default seed if zero)
    output reg  [LEN-1:0] sreg         // lfsr output
    );

    always @(posedge clk) begin
        if (rst) begin
            if (seed != 0)
                sreg <= seed;
            else
                sreg <= {LEN{1'b1}};
        end
        else if (en) begin
            sreg <= {1'b0, sreg[LEN-1:1]} ^ (sreg[0] ? TAPS : {LEN{1'b0}});
        end
    end

endmodule

`timescale 1ns/1ps

module probability_calculator #(
    parameter NUM_QUBITS = 2
)(
    input  wire [15:0]           state_in    [0:2**NUM_QUBITS-1],
    input  wire [NUM_QUBITS-1:0] qubit_index,
    output wire [15:0]           prob_zero,   // P(qubit = 0), escala Q8 (128 = 1.0)
    output wire [15:0]           prob_one     // P(qubit = 1), escala Q8 (128 = 1.0)
);

    localparam N_STATES = 2**NUM_QUBITS;

    // ----------------------------------------------------------
    // Passo 1: calcula |state_i|² para cada estado
    // ----------------------------------------------------------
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

    // ----------------------------------------------------------
    // Passo 2: separa estados onde bit qubit_index == 0 ou == 1
    // e acumula as normas ao quadrado em cada grupo
    // ----------------------------------------------------------

    // Acumuladores parciais: um nó por estado
    wire [31:0] acc_zero [0:N_STATES];   // acumulador P(qubit=0)
    wire [31:0] acc_one  [0:N_STATES];   // acumulador P(qubit=1)

    assign acc_zero[0] = 32'b0;
    assign acc_one [0] = 32'b0;

    genvar j;
    generate
        for (j = 0; j < N_STATES; j = j + 1) begin : gen_acc

            // Verifica se o bit qubit_index do índice j está em 0 ou 1
            wire bit_val = (j >> qubit_index) & 1'b1;

            assign acc_zero[j+1] = acc_zero[j] + (bit_val == 1'b0 ? {16'b0, norm_sq[j]} : 32'b0);
            assign acc_one [j+1] = acc_one [j] + (bit_val == 1'b1 ? {16'b0, norm_sq[j]} : 32'b0);
        end
    endgenerate

    wire [31:0] total_zero = acc_zero[N_STATES];
    wire [31:0] total_one  = acc_one [N_STATES];

    // ----------------------------------------------------------
    // Passo 3: normaliza para escala Q8 (128 = probabilidade 1.0)
    // total_zero + total_one = ||ψ||² (soma total das normas²)
    // prob = total_X * 128 / (total_zero + total_one)
    // ----------------------------------------------------------
    wire [31:0] total_norm_sq = total_zero + total_one;

    // Evita divisão por zero
    assign prob_zero = (total_norm_sq != 0)
                       ? (total_zero * 128) / total_norm_sq
                       : 16'h0000;

    assign prob_one  = (total_norm_sq != 0)
                       ? (total_one  * 128) / total_norm_sq
                       : 16'h0000;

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

module measurement_decision (
    input wire [7:0] random_number,
    input wire [15:0] probability,
    output wire measurement_result
);


    // Use apenas os 7 bits inferiores do LFSR (0 a 127) para comparar com a escala 0..128
assign measurement_result = ({9'b0, random_number[6:0]} < probability) ? 1'b0 : 1'b1;

    
endmodule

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