`timescale 1ns/1ps

module normalize_module (
    input  wire signed [7:0] real_in,
    input  wire signed [7:0] imag_in,
    output wire signed [7:0] real_out,  // ✅ wire, não reg
    output wire signed [7:0] imag_out
);

    // ✅ quadrados sem sinal — magnitude nunca é negativa
    wire [15:0] real_squared;
    wire [15:0] imag_squared;

    // ✅ assign correto dos quadrados
    assign real_squared = real_in * real_in;
    assign imag_squared = imag_in * imag_in;

    wire [15:0] magnitude_squared;
    assign magnitude_squared = real_squared + imag_squared;

    wire [15:0] norm;

    sqrt_int_comb #(.WIDTH(16)) sqrt_inst (
        .rad  (magnitude_squared),
        .root (norm),
        .rem  ()
    );

    // ✅ saídas como wire com assign
    // Escala por 128 (<<7) em vez de 256 (<<8) para evitar overflow em 16 bits
    // real_in é 8 bits com sinal → extende para 16 bits antes de deslocar
    wire signed [15:0] real_scaled = {{8{real_in[7]}}, real_in} <<< 7;
    wire signed [15:0] imag_scaled = {{8{imag_in[7]}}, imag_in} <<< 7;

    // Satura em vez de deixar estourar
    wire signed [15:0] real_div = (norm != 0) ? (real_scaled / $signed({1'b0, norm})) : 16'sd0;
    wire signed [15:0] imag_div = (norm != 0) ? (imag_scaled / $signed({1'b0, norm})) : 16'sd0;

    // Saturação para [-128, 127]
    assign real_out = (real_div > 127)  ?  8'sd127 :
                    (real_div < -128) ? -8'sd128 : real_div[7:0];
    assign imag_out = (imag_div > 127)  ?  8'sd127 :
                    (imag_div < -128) ? -8'sd128 : imag_div[7:0];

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