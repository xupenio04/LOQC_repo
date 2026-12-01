module new_state_complete #(parameter NUM_QUBITS = 3)
(
    input wire [15:0] unitary_matrix [0:2**NUM_QUBITS-1][0:2**NUM_QUBITS-1],
    input wire [15:0] state_in[0:2**NUM_QUBITS-1],
    output wire [15:0] state_out[0:2**NUM_QUBITS-1] 
)

new_state #(.NUM_QUBITS(NUM_QUBITS)) new_state_inst (
    .unitary_matrix(unitary_matrix),
    .state_in(state_in),
    .state_out_normalized(state_out)
);


endmodule


module new_state #(parameter NUM_QUBITS = 1)(
    input wire [15:0] unitary_matrix [0:2**NUM_QUBITS-1][0:2**NUM_QUBITS-1],
    input wire [15:0] state_in[0:2**NUM_QUBITS-1],
    output wire [15:0] state_out_normalized[0:2**NUM_QUBITS-1] 
);

    genvar i, j;

    // FIX: mult_real/imag de volta para [7:0] — complex_mult retorna [7:0]
    // A expansão para [8:0] acontece NA SOMA, não aqui
    wire signed [7:0] mult_real [0:2**NUM_QUBITS-1][0:2**NUM_QUBITS-1];
    wire signed [7:0] mult_imag [0:2**NUM_QUBITS-1][0:2**NUM_QUBITS-1];
    wire [15:0] state_out [0:2**NUM_QUBITS-1];

    generate
        // ------------------------------------------------------------------
        // Bloco 1: instancia complex_mult para cada célula da matriz
        // ------------------------------------------------------------------
        for (i = 0; i < 2**NUM_QUBITS; i = i + 1) begin : row_loop
            for (j = 0; j < 2**NUM_QUBITS; j = j + 1) begin : col_loop
                complex_mult complex_mult_inst (
                    .a_real(unitary_matrix[i][j][15:8]),
                    .a_imag(unitary_matrix[i][j][7:0]),
                    .b_real(state_in[j][15:8]),
                    .b_imag(state_in[j][7:0]),
                    .res_real(mult_real[i][j]),
                    .res_imag(mult_imag[i][j])
                );
            end
        end

        // ------------------------------------------------------------------
        // Bloco 2: soma das linhas com largura suficiente para evitar overflow
        // ------------------------------------------------------------------
        for (i = 0; i < 2**NUM_QUBITS; i = i + 1) begin : output_loop

            if (2**NUM_QUBITS == 1) begin
                // Apenas 1 qubit: sem soma, passa direto
                assign state_out[i] = {mult_real[i][0], mult_imag[i][0]};

            end else if (2**NUM_QUBITS == 2) begin
                // FIX: soma em [8:0] para acomodar 127+127=254 sem overflow,
                //      seguida de saturação para [-128, 127] antes de empacotar
                wire signed [8:0] row_sum_real, row_sum_imag;

                // Extensão de sinal explícita antes de somar
                assign row_sum_real = {mult_real[i][0][7], mult_real[i][0]}
                                    + {mult_real[i][1][7], mult_real[i][1]};
                assign row_sum_imag = {mult_imag[i][0][7], mult_imag[i][0]}
                                    + {mult_imag[i][1][7], mult_imag[i][1]};

                // Saturação: se a soma saiu de [-128,127], fixa nos extremos
                wire signed [7:0] sat_real, sat_imag;
                assign sat_real = (row_sum_real > 9'sh07F) ?  8'sh7F :
                                  (row_sum_real < -9'sh080) ? -8'sh80 :
                                   row_sum_real[7:0];
                assign sat_imag = (row_sum_imag > 9'sh07F) ?  8'sh7F :
                                  (row_sum_imag < -9'sh080) ? -8'sh80 :
                                   row_sum_imag[7:0];

                assign state_out[i] = {sat_real, sat_imag};

            end else begin
                // N qubits: cadeia de somas com largura crescente
                // Usa NUM_QUBITS bits extras para acomodar até 2^N parcelas
                localparam CHAIN_W = 8 + NUM_QUBITS; // bits necessários

                wire signed [CHAIN_W-1:0] temp_sum_real [0:2**NUM_QUBITS-1];
                wire signed [CHAIN_W-1:0] temp_sum_imag [0:2**NUM_QUBITS-1];

                // Primeiro elemento: extensão de sinal para CHAIN_W bits
                assign temp_sum_real[0] = {{NUM_QUBITS{mult_real[i][0][7]}}, mult_real[i][0]};
                assign temp_sum_imag[0] = {{NUM_QUBITS{mult_imag[i][0][7]}}, mult_imag[i][0]};

                for (j = 1; j < 2**NUM_QUBITS; j = j + 1) begin : add_chain
                    assign temp_sum_real[j] = temp_sum_real[j-1]
                                            + {{NUM_QUBITS{mult_real[i][j][7]}}, mult_real[i][j]};
                    assign temp_sum_imag[j] = temp_sum_imag[j-1]
                                            + {{NUM_QUBITS{mult_imag[i][j][7]}}, mult_imag[i][j]};
                end

                // Saturação final para [-128, 127]
                wire signed [7:0] sat_real, sat_imag;
                assign sat_real = (temp_sum_real[2**NUM_QUBITS-1] >  127) ?  8'sh7F :
                                  (temp_sum_real[2**NUM_QUBITS-1] < -128) ? -8'sh80 :
                                   temp_sum_real[2**NUM_QUBITS-1][7:0];
                assign sat_imag = (temp_sum_imag[2**NUM_QUBITS-1] >  127) ?  8'sh7F :
                                  (temp_sum_imag[2**NUM_QUBITS-1] < -128) ? -8'sh80 :
                                   temp_sum_imag[2**NUM_QUBITS-1][7:0];

                assign state_out[i] = {sat_real, sat_imag};
            end
        end
    endgenerate

    normalized_state #(.NUM_QUBITS(NUM_QUBITS)) norm_inst (
        .state_in(state_out),
        .state_out(state_out_normalized),
        .norm_out()
    );

endmodule

module complex_add (
    input signed [7:0] a_real, a_imag,
    input signed [7:0] b_real, b_imag,
    output signed [7:0] res_real, res_imag
);

    wire signed [7:0] sum_real;
    wire signed [7:0] sum_imag;

    assign sum_real = //(a_real[7] == 1'b1 && b_real[7] == 1'b1) ? ((~a_real +1'b1) + (~b_real + 1'b1))  :
               //(a_real[7] == 1'b1 && b_real[7] == 1'b0) ? ((~a_real +1'b1) + b_real) :
               //(a_real[7] == 1'b0 && b_real[7] == 1'b1) ? (a_real + (~b_real +1'b1)) :
               (a_real + b_real);
    assign sum_imag = //(a_imag[7] == 1'b1 && b_imag[7] == 1'b1) ? ((~a_imag +1'b1) + (~b_imag +1'b1))  :
               //(a_imag[7] == 1'b1 && b_imag[7] == 1'b0) ? ((~a_imag +1'b1) + b_imag) :
               //(a_imag[7] == 1'b0 && b_imag[7] == 1'b1) ? (a_imag + (~b_imag +1'b1)) :
               (a_imag + b_imag);

    assign res_real = sum_real;
    assign res_imag = sum_imag;

endmodule

module complex_mult (
    input  signed [7:0] a_real, a_imag,
    input  signed [7:0] b_real, b_imag,
    output signed [7:0] res_real, res_imag
);
    // Produtos completos signed (sem shift prematuro)
    wire signed [15:0] ac = a_real * b_real;
    wire signed [15:0] bd = a_imag * b_imag;
    wire signed [15:0] ad = a_real * b_imag;
    wire signed [15:0] bc = a_imag * b_real;

    wire signed [15:0] real_full = ac - bd;
    wire signed [15:0] imag_full = ad + bc;

    // Arredondamento com shift 7 (escala Q1.7: 1.0 = 127 ≈ 2^7)
    // + saturação para [-128, 127]
    assign res_real = round_sat7(real_full);
    assign res_imag = round_sat7(imag_full);

    function signed [7:0] round_sat7;
        input signed [15:0] x;
        reg signed [15:0] r;
        begin
            // Arredondamento: soma 2^6 (metade do LSB após shift 7) antes de truncar
            r = (x + 16'sh0040) >>> 7;
            if      (r >  127) round_sat7 =  8'sh7F;
            else if (r < -128) round_sat7 = -8'sh80;
            else               round_sat7 = r[7:0];
        end
    endfunction
endmodule

// module complex_mult (
//     input signed [7:0] a_real, a_imag,
//     input signed [7:0] b_real, b_imag,
//     output signed [7:0] res_real, res_imag
// );

//     wire signed [15:0] ac;
//     wire signed [15:0] ad;
//     wire signed [15:0] bc;
//     wire signed [15:0] bd;

//     ac_mult ac_mult_inst (
//         .a_real(a_real),
//         .b_real(b_real),
//         .ac(ac)
//     );

//     ad_mult  ad_mult_inst (
//         .a_real(a_real),
//         .b_imag(b_imag),
//         .ad(ad)
//     );

//     bc_mult  bc_mult_inst (
//         .a_imag(a_imag),
//         .b_real(b_real),
//         .bc(bc)
//     );

//     bd_mult bd_mult_inst (
//         .a_imag(a_imag),
//         .b_imag(b_imag),
//         .bd(bd)
//     );

//     wire [15:0] real_part = ac - bd;
//     wire [15:0] imag_part = ad + bc;

//     round  round_real_inst (
//         .in(real_part),
//         .out(res_real)
//     );

//     round round_imag_inst (
//         .in(imag_part),
//         .out(res_imag)
//     );


// endmodule

module ac_mult
(input signed [7:0] a_real,
 input signed [7:0] b_real,
 output signed [15:0] ac
 );

    localparam SHIFT_BITS=8, MULTIPLY_BITS=1;
    wire signed [15:0] mult;

   assign mult =
    (a_real == 8'b00000000 || b_real == 8'b00000000) ? 16'b0 :
    (a_real == 8'b01111111 && b_real != 8'b10000000 && b_real != 8'b00000000)     ? {b_real-1'b1, 8'b0} :
    ((a_real == 8'b01111111 && b_real == 8'b10000000))     ? {~a_real + 1'b1, 8'b0}    :
    ((a_real == 8'b10000000 && b_real == 8'b01111111))     ? {~b_real + 1'b1, 8'b0}    :
    (a_real == 8'b10000000 && b_real != 8'b00000000 && b_real != 8'b10000000)    ? {~b_real + 1'b1, 8'b0} :
    (a_real == 8'b10000000 && b_real == 8'b10000000)     ? {~b_real, 8'b0} :
    (a_real != 8'b01111111 && a_real != 8'b10000000 && b_real == 8'b01111111) ? {a_real-1'b1
    , 8'b0}:
    (a_real != 8'b01111111 && a_real != 8'b10000000 && b_real == 8'b10000000 && a_real != 8'b00000000) ? {~a_real + 1'b1, 8'b0}:
    (a_real[7] == 1'b1 && b_real[7] == 1'b1) ? ({8'b0,(~a_real +1'b1)} * {8'b0,(~b_real +1'b1)})  <<< MULTIPLY_BITS :
    (a_real[7] == 1'b1 && b_real[7] == 1'b0) ? ~(({8'b0,(~a_real +1'b1)} * {8'b0,b_real})) + 1'b1 <<< MULTIPLY_BITS :
    (a_real[7] == 1'b0 && b_real[7] == 1'b1) ? ~(({8'b0,a_real} * {8'b0,(~b_real +1'b1)})) + 1'b1 <<< MULTIPLY_BITS :
    (({8'b0,a_real} * {8'b0,b_real})) <<< MULTIPLY_BITS;



    assign ac = mult ;
endmodule


module ad_mult
(input signed [7:0] a_real,
 input signed [7:0] b_imag,
 output signed [15:0] ad
 );
    localparam SHIFT_BITS=8, MULTIPLY_BITS=1;
    wire signed [15:0] mult;

   assign mult =
    (a_real == 8'b00000000 || b_imag == 8'b00000000) ? 16'b0 :
    (a_real == 8'b01111111 && b_imag != 8'b10000000 && b_imag != 8'b00000000)     ? {b_imag-1'b1, 8'b0} :
    ((a_real == 8'b01111111 && b_imag == 8'b10000000))     ? {~a_real + 1'b1, 8'b0}    :
    ((a_real == 8'b10000000 && b_imag == 8'b01111111))     ? {~b_imag + 1'b1, 8'b0}    :
    (a_real == 8'b10000000 && b_imag != 8'b00000000 && b_imag != 8'b10000000)    ? {~b_imag + 1'b1, 8'b0} :
    (a_real == 8'b10000000 && b_imag == 8'b10000000)     ? {~b_imag, 8'b0} :
    (a_real != 8'b01111111 && a_real != 8'b10000000 && b_imag == 8'b01111111) ? {a_real-1'b1
    , 8'b0}:
    (a_real != 8'b01111111 && a_real != 8'b10000000 && b_imag == 8'b10000000 && a_real != 8'b00000000) ? {~a_real + 1'b1, 8'b0}:
    (a_real[7] == 1'b1 && b_imag[7] == 1'b1) ? (({8'b0,(~a_real +1'b1)} * {8'b0,(~b_imag +1'b1)}))  <<< MULTIPLY_BITS :
    (a_real[7] == 1'b1 && b_imag[7] == 1'b0) ? ~(({8'b0,(~a_real +1'b1)} * {8'b0,b_imag})) + 1'b1 <<< MULTIPLY_BITS :
    (a_real[7] == 1'b0 && b_imag[7] == 1'b1) ? ~(({8'b0,a_real} * {8'b0,(~b_imag +1'b1)})) + 1'b1 <<< MULTIPLY_BITS :
    ((({8'b0,a_real} * {8'b0,b_imag})) <<< MULTIPLY_BITS);

    assign ad = mult;
    

endmodule

module bc_mult 
(input signed [7:0] a_imag,
 input signed [7:0] b_real,
 output signed [15:0] bc
 );

    localparam SHIFT_BITS=8, MULTIPLY_BITS=1;
    wire signed [15:0] mult;

   assign mult =
    (a_imag == 8'b00000000 || b_real == 8'b00000000) ? 16'b0 :
    (a_imag == 8'b01111111 && b_real != 8'b10000000 && b_real != 8'b00000000)     ? {b_real-1'b1, 8'b0} :
    ((a_imag == 8'b01111111 && b_real == 8'b10000000))     ? {~a_imag + 1'b1, 8'b0}    :
    ((a_imag == 8'b10000000 && b_real == 8'b01111111))     ? {~b_real + 1'b1, 8'b0}    :
    (a_imag == 8'b10000000 && b_real != 8'b00000000 && b_real != 8'b10000000)    ? {~b_real + 1'b1, 8'b0} :
    (a_imag == 8'b10000000 && b_real == 8'b10000000)     ? {~b_real, 8'b0} :
    (a_imag != 8'b01111111 && a_imag != 8'b10000000 && b_real == 8'b01111111) ? {a_imag-1'b1
    , 8'b0}:
    (a_imag != 8'b01111111 && a_imag != 8'b10000000 && b_real == 8'b10000000 && a_imag != 8'b00000000) ? {~a_imag + 1'b1, 8'b0}:
    (a_imag[7] == 1'b1 && b_real[7] == 1'b1) ? (({8'b0,(~a_imag +1'b1)} * {8'b0,(~b_real +1'b1)}))  <<< MULTIPLY_BITS :
    (a_imag[7] == 1'b1 && b_real[7] == 1'b0) ? ~(({8'b0,(~a_imag +1'b1)} * {8'b0,b_real})) + 1'b1 <<< MULTIPLY_BITS :
    (a_imag[7] == 1'b0 && b_real[7] == 1'b1) ? ~(({8'b0,a_imag} * {8'b0,(~b_real +1'b1)})) + 1'b1 <<< MULTIPLY_BITS :
    ((({8'b0,a_imag} * {8'b0,b_real})) <<< MULTIPLY_BITS);



    assign bc = mult;
endmodule


module bd_mult 
(input signed [7:0] a_imag,
 input signed [7:0] b_imag,
 output signed [15:0] bd
 );

    localparam SHIFT_BITS=8, MULTIPLY_BITS=1;
    wire signed [15:0] mult;

    assign mult =
    (a_imag == 8'b00000000 || b_imag == 8'b00000000) ? 16'b0 :
    (a_imag == 8'b01111111 && b_imag != 8'b10000000 && b_imag != 8'b00000000)     ? {b_imag-1'b1, 8'b0} :
    ((a_imag == 8'b01111111 && b_imag == 8'b10000000))     ? {~a_imag + 1'b1, 8'b0}    :
    ((a_imag == 8'b10000000 && b_imag == 8'b01111111))     ? {~b_imag + 1'b1, 8'b0}    :
    (a_imag == 8'b10000000 && b_imag != 8'b00000000 && b_imag != 8'b10000000)    ? {~b_imag + 1'b1, 8'b0} :
    (a_imag == 8'b10000000 && b_imag == 8'b10000000)     ? {~b_imag, 8'b0} :
    (a_imag != 8'b01111111 && a_imag != 8'b10000000 && b_imag == 8'b01111111) ? {a_imag-1'b1
    , 8'b0}:
    (a_imag != 8'b01111111 && a_imag != 8'b10000000 && b_imag == 8'b10000000 && a_imag != 8'b00000000) ? {~a_imag + 1'b1, 8'b0}:
    (a_imag[7] == 1'b1 && b_imag[7] == 1'b1) ? (({8'b0,(~a_imag +1'b1)} * {8'b0,(~b_imag +1'b1)}))  <<< MULTIPLY_BITS :
    (a_imag[7] == 1'b1 && b_imag[7] == 1'b0) ? ~(({8'b0,(~a_imag +1'b1)} * {8'b0,b_imag})) + 1'b1 <<< MULTIPLY_BITS :
    (a_imag[7] == 1'b0 && b_imag[7] == 1'b1) ? ~(({8'b0,a_imag} * {8'b0,(~b_imag +1'b1)})) + 1'b1 <<< MULTIPLY_BITS :
    (({8'b0,a_imag} * {8'b0,b_imag})) <<< MULTIPLY_BITS;


    assign bd = mult;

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

    wire [31:0] norm_sum;
    wire [31:0] norm_sq_ext [0:N_STATES-1];

    genvar j;
    generate
        for (j = 0; j < N_STATES; j = j + 1) begin : gen_ext
            assign norm_sq_ext[j] = {16'b0, norm_sq[j]};  // zero-extend
        end
    endgenerate

    wire [31:0] partial_sum [0:N_STATES];
    assign partial_sum[0] = 32'b0;

    genvar j2;
    generate
        for (j2 = 0; j2 < N_STATES; j2 = j2 + 1) begin : gen_sum
            assign partial_sum[j2+1] = partial_sum[j2] + norm_sq_ext[j2];
        end
    endgenerate

    assign norm_sum = partial_sum[N_STATES];

    wire [31:0] norm_root;

    sqrt_int_comb #(.WIDTH(32)) sqrt_inst (
        .rad  (norm_sum),
        .root (norm_root),
        .rem  ()
    );

    assign norm_out = norm_root[15:0];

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


module kronecker_product #(
    parameter NUM_QUBITS_A = 1,
    parameter NUM_QUBITS_B = 1
)(
    input  wire signed [15:0] matrix_a     [0:2**NUM_QUBITS_A-1][0:2**NUM_QUBITS_A-1],
    input  wire signed [15:0] matrix_b     [0:2**NUM_QUBITS_B-1][0:2**NUM_QUBITS_B-1],
    output wire signed [15:0] result_matrix [0:2**(NUM_QUBITS_A+NUM_QUBITS_B)-1]
                                            [0:2**(NUM_QUBITS_A+NUM_QUBITS_B)-1]
);
    localparam DIM_A = 2**NUM_QUBITS_A;
    localparam DIM_B = 2**NUM_QUBITS_B;

    genvar i, j, k, l;
    generate
        for (i = 0; i < DIM_A; i = i + 1) begin : gi
            for (j = 0; j < DIM_A; j = j + 1) begin : gj
                for (k = 0; k < DIM_B; k = k + 1) begin : gk
                    for (l = 0; l < DIM_B; l = l + 1) begin : gl
                        // Multiplicação Q7: produto de 32 bits, shift 7 → Q7
                        wire signed [31:0] prod;
                        assign prod = matrix_a[i][j] * matrix_b[k][l];
                        assign result_matrix[i*DIM_B+k][j*DIM_B+l] = prod >>> 7;
                    end
                end
            end
        end
    endgenerate
endmodule


module kronecker_chain_3 (
    input  wire signed [15:0] gate_a [0:1][0:1],
    input  wire signed [15:0] gate_b [0:1][0:1],
    input  wire signed [15:0] gate_c [0:1][0:1],
    output wire signed [15:0] result [0:7][0:7]
);
    wire signed [15:0] ab [0:3][0:3];

    kronecker_product #(.NUM_QUBITS_A(1), .NUM_QUBITS_B(1)) u_s0 (
        .matrix_a(gate_a), .matrix_b(gate_b), .result_matrix(ab)
    );

    kronecker_product #(.NUM_QUBITS_A(2), .NUM_QUBITS_B(1)) u_s1 (
        .matrix_a(ab), .matrix_b(gate_c), .result_matrix(result)
    );
endmodule


module hzx_example (
    output wire signed [15:0] result [0:7][0:7]
);
    localparam signed [15:0] PH = 16'h005A;   // +1/√2 ≈ +90  (128 × 0.7071)
    localparam signed [15:0] NH = 16'hFFA6;   // -1/√2 ≈ -90
    localparam signed [15:0] P1 = 16'h007F;   // +1.0  = +128
    localparam signed [15:0] N1 = 16'hFF80;   // -1.0  = -128
    localparam signed [15:0] ZR = 16'h0000;   //  0.0  =    0

    wire signed [15:0] gate_h [0:1][0:1];
    assign gate_h[0][0] = PH; assign gate_h[0][1] = PH;
    assign gate_h[1][0] = PH; assign gate_h[1][1] = NH;

    wire signed [15:0] gate_z [0:1][0:1];
    assign gate_z[0][0] = P1; assign gate_z[0][1] = ZR;
    assign gate_z[1][0] = ZR; assign gate_z[1][1] = N1;

    wire signed [15:0] gate_x [0:1][0:1];
    assign gate_x[0][0] = ZR; assign gate_x[0][1] = P1;
    assign gate_x[1][0] = P1; assign gate_x[1][1] = ZR;

    kronecker_chain_3 u_hzx (
        .gate_a(gate_h),
        .gate_b(gate_z),
        .gate_c(gate_x),
        .result(result)
    );
endmodule