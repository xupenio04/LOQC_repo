module matrixes #(parameter NUM_QUBITS = 1);

    localparam DIM = 2**NUM_QUBITS;
    localparam DIM_ONE_QUBIT_MATRIX   = 2;
    localparam DIM_TWO_QUBITS_MATRIX  = 4;
    localparam DIM_THREE_QUBITS_MATRIX = 8;

    localparam signed [15:0] PH   = 16'h005A;   // +90  (+1/√2 em Q7)
    localparam signed [15:0] NH   = 16'hFFA6;   // -90  (-1/√2 em Q7)
    localparam signed [15:0] ZERO = 16'h0000;
    localparam signed [15:0] P1   = 16'h007F;   // +127 (+1.0 em Q7)
    localparam signed [15:0] N1   = 16'hFF80;   // -128 (-1.0 em Q7)

    // ─── Hadamard Gate (H) ───────────────────────────────────────────
    // [ 1/√2   1/√2 ]
    // [ 1/√2  -1/√2 ]
    wire signed [15:0] gate_h [0:DIM_ONE_QUBIT_MATRIX-1][0:DIM_ONE_QUBIT_MATRIX-1];
    assign gate_h[0][0] = PH;   assign gate_h[0][1] = PH;
    assign gate_h[1][0] = PH;   assign gate_h[1][1] = NH;

    // ─── Pauli-Z Gate (Z) ────────────────────────────────────────────
    // [ 1   0 ]
    // [ 0  -1 ]
    wire signed [15:0] gate_z [0:DIM_ONE_QUBIT_MATRIX-1][0:DIM_ONE_QUBIT_MATRIX-1];
    assign gate_z[0][0] = P1;   assign gate_z[0][1] = ZERO;
    assign gate_z[1][0] = ZERO; assign gate_z[1][1] = N1;

    // ─── Pauli-X Gate (X) / NOT quântico ─────────────────────────────
    // [ 0  1 ]
    // [ 1  0 ]
    wire signed [15:0] gate_x [0:DIM_ONE_QUBIT_MATRIX-1][0:DIM_ONE_QUBIT_MATRIX-1];
    assign gate_x[0][0] = ZERO; assign gate_x[0][1] = P1;
    assign gate_x[1][0] = P1;   assign gate_x[1][1] = ZERO;

    // ─── Identity Gate (I) — dimensão parametrizada ───────────────────
    // Diagonal principal = 1, resto = 0
    wire signed [15:0] gate_i [0:DIM-1][0:DIM-1];
    genvar gi, gj;
    generate
        for (gi = 0; gi < DIM; gi++) begin : row_i
            for (gj = 0; gj < DIM; gj++) begin : col_i
                assign gate_i[gi][gj] = (gi == gj) ? P1 : ZERO;
            end
        end
    endgenerate

    // ─── CNOT Gate ────────────────────────────────────────────────────
    // [ 1 0 0 0 ]
    // [ 0 1 0 0 ]
    // [ 0 0 0 1 ]
    // [ 0 0 1 0 ]
    wire signed [15:0] gate_cnot [0:DIM_TWO_QUBITS_MATRIX-1][0:DIM_TWO_QUBITS_MATRIX-1];
    genvar ci, cj;
    generate
        for (ci = 0; ci < DIM_TWO_QUBITS_MATRIX; ci++) begin : row_cnot
            for (cj = 0; cj < DIM_TWO_QUBITS_MATRIX; cj++) begin : col_cnot
                assign gate_cnot[ci][cj] =
                    ((ci == 0 && cj == 0) ||
                     (ci == 1 && cj == 1) ||
                     (ci == 2 && cj == 3) ||
                     (ci == 3 && cj == 2)) ? P1 : ZERO;
            end
        end
    endgenerate

    // ─── Toffoli Gate (CCNOT) ─────────────────────────────────────────
    // Identidade 8x8, exceto nas linhas 6 e 7 que são trocadas
    // [ 1 0 0 0 0 0 0 0 ]
    // [ 0 1 0 0 0 0 0 0 ]
    // [ 0 0 1 0 0 0 0 0 ]
    // [ 0 0 0 1 0 0 0 0 ]
    // [ 0 0 0 0 1 0 0 0 ]
    // [ 0 0 0 0 0 1 0 0 ]
    // [ 0 0 0 0 0 0 0 1 ]
    // [ 0 0 0 0 0 0 1 0 ]
    wire signed [15:0] gate_toffoli [0:DIM_THREE_QUBITS_MATRIX-1][0:DIM_THREE_QUBITS_MATRIX-1];
    genvar ti, tj;
    generate
        for (ti = 0; ti < DIM_THREE_QUBITS_MATRIX; ti++) begin : row_toffoli
            for (tj = 0; tj < DIM_THREE_QUBITS_MATRIX; tj++) begin : col_toffoli
                assign gate_toffoli[ti][tj] =
                    ((ti == 6 && tj == 7) ||
                     (ti == 7 && tj == 6)) ? P1 :
                    (ti == tj)             ? P1 : ZERO;
            end
        end
    endgenerate

   
    wire signed [15:0] gate_hx [0:DIM_TWO_QUBITS_MATRIX-1][0:DIM_TWO_QUBITS_MATRIX-1]=
    {
        {ZERO, PH, ZERO, PH},
        {PH, ZERO, PH, ZERO},
        {ZERO, PH, NH, ZERO},
        {PH, ZERO, ZERO, NH}
    };

    wire signed [15:0] gate_xh [0:DIM_TWO_QUBITS_MATRIX-1][0:DIM_TWO_QUBITS_MATRIX-1]=
    {
        {ZERO, ZERO, PH, PH},
        {ZERO, ZERO, PH, NH},
        {PH, PH, ZERO, ZERO},
        {PH, NH, ZERO, ZERO}
    };

endmodule