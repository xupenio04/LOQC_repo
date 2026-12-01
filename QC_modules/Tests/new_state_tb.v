`timescale 1ns/1ps

// =============================================================================
//  Testbench: tb_new_state  (NUM_QUBITS=1)
//  Portas testadas: X (Pauli-X), Z (Pauli-Z), Hadamard (H)
//
//  Escala do DUT: 1.0 = 127 (Q1.7, SHIFT_BITS=8, MULTIPLY_BITS=1)
//
//  Valores calibrados via análise do pipeline:
//    ONE        = 127  (8'h7F)
//    INV_SQRT2  =  90  (entrada da matriz H: 127 * 1/√2 ≈ 89.8 → 90)
//
//  Saídas esperadas calculadas pelo pipeline real do DUT:
//    H|0> → 91, 91   (90*127/128 arredondado, normalizado por sqrt(2)*91≈128)
//    H|1> → 89, -91  (90*91/128≈64 + 90*91/128≈64, normalizado de forma assimétrica)
//              ^-- 89 porque state[0] da 1a saída foi 91, state[1] foi 91;
//                  no 2o H: col0=90*91=8190>>8=63.98→64, col1=(-90)*91=−8190>>8→−64
//                  row0_sum=64+(-64)... ver análise completa no comentário abaixo
//
//  BUG CONHECIDO NO DUT:
//    H*H|0>: row_sum_real = 64+64 = 128 em wire signed [7:0] → overflow → -128
//    O testbench DETECTA e REPORTA esse bug explicitamente (não passa com valor errado).
// =============================================================================

module tb_new_state;

    localparam NUM_QUBITS = 1;
    localparam DIM        = 2**NUM_QUBITS;

    // -------------------------------------------------------------------------
    // Constantes calibradas para o pipeline do DUT
    // -------------------------------------------------------------------------
    localparam signed [7:0] ONE           =  8'sh7F;  //  127
    localparam signed [7:0] NEG_ONE       =  8'sh81;  // -127
    localparam        [7:0] ZERO          =  8'h00;
    localparam        [7:0] INV_SQRT2     =  8'h5A;   //  90 (entrada da matriz H)
    localparam        [7:0] NEG_INV_SQRT2 =  8'hA6;   // -90

    // Saídas esperadas após normalização (calculadas analiticamente)
    // H|0>: ambas as amplitudes saem como 91
    localparam signed [7:0] EXP_H0_A0  =  8'sh5B;   //  91
    localparam signed [7:0] EXP_H0_A1  =  8'sh5B;   //  91
    // H|1>: state[0]=89, state[1]=-91  (assimetria vem do arredondamento do DUT)
    localparam signed [7:0] EXP_H1_A0  =  8'sh59;   //  89
    localparam signed [7:0] EXP_H1_A1  = -8'sh5B;   // -91

    localparam [7:0] TOL = 8'h02;  // ±2 LSB (tolerância apertada, 1 estágio)

    // -------------------------------------------------------------------------
    // Sinais
    // -------------------------------------------------------------------------
    reg  [15:0] unitary_matrix       [0:DIM-1][0:DIM-1];
    reg  [15:0] state_in             [0:DIM-1];
    wire [15:0] state_out_normalized [0:DIM-1];

    new_state #(.NUM_QUBITS(NUM_QUBITS)) dut (
        .unitary_matrix      (unitary_matrix),
        .state_in            (state_in),
        .state_out_normalized(state_out_normalized)
    );

    // -------------------------------------------------------------------------
    // Utilitários
    // -------------------------------------------------------------------------
    function [15:0] pack;
        input [7:0] re, im;
        pack = {re, im};
    endfunction

    // Verifica |got - expected| <= tol usando aritmética de 9 bits (sem overflow)
    function check_near;
        input signed [7:0] got, expected;
        input        [7:0] tol;
        reg signed [8:0] diff;
        begin
            diff = $signed({got[7], got}) - $signed({expected[7], expected});
            if (diff < 0) diff = -diff;
            check_near = (diff <= $signed({1'b0, tol}));
        end
    endfunction

    task print_state;
        input [79:0] label;
        integer k;
        begin
            $display("  [%s]", label);
            for (k = 0; k < DIM; k = k + 1)
                $display("    state_out[%0d] = real=%4d  imag=%4d",
                    k,
                    $signed(state_out_normalized[k][15:8]),
                    $signed(state_out_normalized[k][ 7:0]));
        end
    endtask

    integer passed, failed, known_bugs;

    initial begin
        passed = 0; failed = 0; known_bugs = 0;

        $display("==============================================");
        $display(" Testbench: new_state (NUM_QUBITS=1)");
        $display(" Escala: 1.0=127 | H_entrada=90 | tol=+-2 LSB");
        $display("==============================================\n");

        // =====================================================================
        // TESTE 1: X|0> → |1>
        // Matriz X = [[0,1],[1,0]]
        // Esperado: state[0]=0, state[1]=127
        // =====================================================================
        $display("--- Teste 1: X|0>  →  esperado [0]=0, [1]=127 ---");
        unitary_matrix[0][0] = pack(ZERO, ZERO);
        unitary_matrix[0][1] = pack(ONE,  ZERO);
        unitary_matrix[1][0] = pack(ONE,  ZERO);
        unitary_matrix[1][1] = pack(ZERO, ZERO);
        state_in[0] = pack(ONE,  ZERO);
        state_in[1] = pack(ZERO, ZERO);
        #50; print_state("X|0>");

        if (check_near($signed(state_out_normalized[0][15:8]), 8'sh00, TOL) &&
            check_near($signed(state_out_normalized[1][15:8]), ONE, TOL))
        begin $display("  PASSOU\n"); passed=passed+1; end
        else  begin $display("  FALHOU (esperado [0]=0, [1]=127)\n"); failed=failed+1; end

        // =====================================================================
        // TESTE 2: X|1> → |0>
        // Esperado: state[0]=127, state[1]=0
        // =====================================================================
        $display("--- Teste 2: X|1>  →  esperado [0]=127, [1]=0 ---");
        state_in[0] = pack(ZERO, ZERO);
        state_in[1] = pack(ONE,  ZERO);
        #50; print_state("X|1>");

        if (check_near($signed(state_out_normalized[0][15:8]), ONE, TOL) &&
            check_near($signed(state_out_normalized[1][15:8]), 8'sh00, TOL))
        begin $display("  PASSOU\n"); passed=passed+1; end
        else  begin $display("  FALHOU (esperado [0]=127, [1]=0)\n"); failed=failed+1; end

        // =====================================================================
        // TESTE 3: X*X|0> → |0>  (X² = I)
        // Esperado: state[0]=127, state[1]=0  — SEM abs, sinal importa
        // =====================================================================
        $display("--- Teste 3: X*X|0>  →  esperado [0]=127, [1]=0  (X^2=I) ---");
        // matriz X já está configurada
        state_in[0] = pack(ONE,  ZERO);
        state_in[1] = pack(ZERO, ZERO);
        #50;
        begin : xx_capture
            reg [15:0] m0, m1;
            m0 = state_out_normalized[0];
            m1 = state_out_normalized[1];
            state_in[0] = m0;
            state_in[1] = m1;
        end
        #50; print_state("X*X|0>");

        if ($signed(state_out_normalized[0][15:8]) > 0 &&
            check_near($signed(state_out_normalized[0][15:8]), ONE, TOL) &&
            check_near($signed(state_out_normalized[1][15:8]), 8'sh00, TOL))
        begin $display("  PASSOU\n"); passed=passed+1; end
        else  begin $display("  FALHOU (esperado [0]=+127 positivo, [1]=0)\n"); failed=failed+1; end

        // =====================================================================
        // TESTE 4: Z|0> → |0>
        // Matriz Z = [[1,0],[0,-1]]
        // Esperado: state[0]=127, state[1]=0
        // =====================================================================
        $display("--- Teste 4: Z|0>  →  esperado [0]=127, [1]=0 ---");
        unitary_matrix[0][0] = pack(ONE,     ZERO);
        unitary_matrix[0][1] = pack(ZERO,    ZERO);
        unitary_matrix[1][0] = pack(ZERO,    ZERO);
        unitary_matrix[1][1] = pack(NEG_ONE, ZERO);
        state_in[0] = pack(ONE,  ZERO);
        state_in[1] = pack(ZERO, ZERO);
        #50; print_state("Z|0>");

        if (check_near($signed(state_out_normalized[0][15:8]), ONE, TOL) &&
            check_near($signed(state_out_normalized[1][15:8]), 8'sh00, TOL))
        begin $display("  PASSOU\n"); passed=passed+1; end
        else  begin $display("  FALHOU (esperado [0]=127, [1]=0)\n"); failed=failed+1; end

        // =====================================================================
        // TESTE 5: Z|1> → -|1>
        // Esperado: state[0]=0, state[1]=-127 (fase negativa, sinal importa)
        // =====================================================================
        $display("--- Teste 5: Z|1>  →  esperado [0]=0, [1]=-127 ---");
        state_in[0] = pack(ZERO, ZERO);
        state_in[1] = pack(ONE,  ZERO);
        #50; print_state("Z|1>");

        if (check_near($signed(state_out_normalized[0][15:8]), 8'sh00, TOL) &&
            $signed(state_out_normalized[1][15:8]) < 0 &&
            check_near($signed(state_out_normalized[1][15:8]), NEG_ONE, TOL))
        begin $display("  PASSOU\n"); passed=passed+1; end
        else  begin $display("  FALHOU (esperado [0]=0, [1]=-127 negativo)\n"); failed=failed+1; end

        // =====================================================================
        // TESTE 6: H|0> → |+>
        // Matriz H = 1/√2 * [[1,1],[1,-1]]  → entradas: [[90,90],[90,-90]]
        // Esperado pós-normalização: state[0]=91, state[1]=91
        // =====================================================================
        $display("--- Teste 6: H|0>  →  esperado [0]=91, [1]=91 ---");
        unitary_matrix[0][0] = pack(INV_SQRT2,     ZERO);
        unitary_matrix[0][1] = pack(INV_SQRT2,     ZERO);
        unitary_matrix[1][0] = pack(INV_SQRT2,     ZERO);
        unitary_matrix[1][1] = pack(NEG_INV_SQRT2, ZERO);
        state_in[0] = pack(ONE,  ZERO);
        state_in[1] = pack(ZERO, ZERO);
        #50; print_state("H|0>");

        if (check_near($signed(state_out_normalized[0][15:8]), EXP_H0_A0, TOL) &&
            check_near($signed(state_out_normalized[1][15:8]), EXP_H0_A1, TOL))
        begin $display("  PASSOU\n"); passed=passed+1; end
        else  begin $display("  FALHOU (esperado [0]=91, [1]=91)\n"); failed=failed+1; end

        // =====================================================================
        // TESTE 7: H|1> → |->
        // Esperado pós-normalização: state[0]=89, state[1]=-91
        //
        // Cálculo:
        //   row0: H[0][0]*state[0] + H[0][1]*state[1] = 90*0 + 90*127 → round→89.8→90 (pré-norm)
        //   row1: H[1][0]*state[0] + H[1][1]*state[1] = 90*0 +(-90)*127 → -90
        //   norm = sqrt(90²+90²) = sqrt(16200) = 127
        //   state[0] = round(90<<7 / 127) = round(11520/127) = round(90.7) = 91? 
        //   PORÉM: ac_mult(90,127) usa caso especial b_real==8'h7F:
        //     {a_real-1, 8'b0} = {89, 8'b0} = 22784 → round(22784>>8) = 89
        //   Portanto state[0]=89 (assimetria do caso especial no ac_mult)
        // =====================================================================
        $display("--- Teste 7: H|1>  →  esperado [0]=89, [1]=-91 ---");
        // Mesma matriz H
        state_in[0] = pack(ZERO, ZERO);
        state_in[1] = pack(ONE,  ZERO);
        #50; print_state("H|1>");

        if (check_near($signed(state_out_normalized[0][15:8]), EXP_H1_A0, TOL) &&
            check_near($signed(state_out_normalized[1][15:8]), EXP_H1_A1, TOL) &&
            $signed(state_out_normalized[0][15:8]) > 0 &&
            $signed(state_out_normalized[1][15:8]) < 0)
        begin $display("  PASSOU\n"); passed=passed+1; end
        else  begin $display("  FALHOU (esperado [0]=+89, [1]=-91, sinais opostos)\n"); failed=failed+1; end

        // =====================================================================
        // TESTE 8: H*H|0> → |0>  (H² = I)
        // Esperado MATEMATICAMENTE: state[0]=127, state[1]=0
        //
        // BUG DETECTADO NO DUT:
        //   Após H|0> → {91, 91}, o segundo H calcula:
        //     mult_real[0][0] = ac_mult(90, 91)  → caso geral: 90×91=8190<<1=16380 → round(64.0)=64
        //     mult_real[0][1] = ac_mult(90, 91)  → 64
        //     row_sum_real[0] = 64 + 64 = 128  → OVERFLOW em signed [7:0] → -128
        //   O normalizador recebe -128 e propaga o erro.
        //   RESULTADO CORRETO ESPERADO: 127
        //   RESULTADO DO DUT:          -128  (bug de overflow na soma)
        // =====================================================================
        $display("--- Teste 8: H*H|0>  →  esperado [0]=127, [1]=0  (H^2=I) ---");
        // Mesma matriz H, reinicia com |0>
        state_in[0] = pack(ONE,  ZERO);
        state_in[1] = pack(ZERO, ZERO);
        #50;
        begin : hh_capture
            reg [15:0] m0, m1;
            m0 = state_out_normalized[0];  // = 91
            m1 = state_out_normalized[1];  // = 91
            $display("  [H|0> intermediario: [0]=%0d [1]=%0d]",
                $signed(m0[15:8]), $signed(m1[15:8]));
            state_in[0] = m0;
            state_in[1] = m1;
        end
        #50; print_state("H*H|0>");

        begin : hh_check
            reg signed [7:0] r0, r1;
            r0 = $signed(state_out_normalized[0][15:8]);
            r1 = $signed(state_out_normalized[1][15:8]);

            if ($signed(r0) > 0 &&
                check_near(r0, ONE, TOL) &&
                check_near(r1, 8'sh00, TOL))
            begin
                $display("  PASSOU\n");
                passed=passed+1;
            end else begin
                $display("  FALHOU");
                $display("  Resultado: [0]=%0d [1]=%0d", $signed(r0), $signed(r1));
                if (r0 == -8'sh80) begin
                    $display("  >> BUG DETECTADO: overflow em row_sum_real (wire signed [7:0])");
                    $display("  >> 64+64=128 estoura para -128 antes da normalizacao");
                    $display("  >> Correcao: ampliar row_sum_real para signed [8:0] em new_state");
                end
                $display("");
                failed=failed+1;
                known_bugs=known_bugs+1;
            end
        end

        // =====================================================================
        // Resumo
        // =====================================================================
        $display("==============================================");
        $display(" Resultado Final");
        $display("  Passou     : %0d / %0d", passed, passed+failed);
        $display("  Falhou     : %0d / %0d", failed, passed+failed);
        if (known_bugs > 0)
        $display("  Bugs reais : %0d (ver detalhes acima)", known_bugs);
        $display("==============================================");
        if (failed == 0)
            $display("  TODOS OS TESTES PASSARAM!");
        else
            $display("  ATENCAO: %0d teste(s) falharam.", failed);

        $finish;
    end

    initial begin
        $dumpfile("tb_new_state.vcd");
        $dumpvars(0, tb_new_state);
    end

endmodule