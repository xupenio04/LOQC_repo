
//  kronecker_product
//  Calcula result = matrix_a ⊗ matrix_b com aritmética Q7.
//  result[i*DIM_B+k][j*DIM_B+l] = (a[i][j] * b[k][l]) >> 7
// =============================================================================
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


// =============================================================================
//  kronecker_chain_3
//  Calcula gate_a ⊗ gate_b ⊗ gate_c  (três portas de 1 qubit → 8×8).
//
//  Encadeamento explícito sem array slices:
//    Estágio 0 : gate_a ⊗ gate_b  →  ab[4×4]
//    Estágio 1 : ab     ⊗ gate_c  →  result[8×8]
// =============================================================================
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


// =============================================================================
//  hzx_example
//  Instancia kronecker_chain_3 com H, Z, X em ponto fixo Q8.
//
//    H = (1/√2)·[[1,1],[1,−1]]  → [[0x00B5,0x00B5],[0x00B5,0xFF4B]]
//    Z = [[1,0],[0,−1]]          → [[0x0100,0x0000],[0x0000,0xFF00]]
//    X = [[0,1],[1, 0]]          → [[0x0000,0x0100],[0x0100,0x0000]]
// =============================================================================
module hzx_example (
    output wire signed [15:0] result [0:7][0:7]
);
    localparam signed [15:0] PH = 16'h005A;   // +1/√2 ≈ +90  (128 × 0.7071)
    localparam signed [15:0] NH = 16'hFFA6;   // -1/√2 ≈ -90
    localparam signed [15:0] P1 = 16'h007F;   // +1.0  = +127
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