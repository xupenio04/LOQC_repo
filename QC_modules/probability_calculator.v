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