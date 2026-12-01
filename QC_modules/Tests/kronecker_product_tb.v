// =============================================================================
//  tb_hzx_example.v
//  Testbench para hzx_example — verifica H ⊗ Z ⊗ X via kronecker_chain_3.
//
//  Compile e execute:
//    iverilog -g2012 -o sim kronecker_chain.v tb_hzx_example.v && vvp sim
//
//  Resultado analítico correto de H ⊗ Z ⊗ X em Q8:
//
//       c0     c1     c2     c3     c4     c5     c6     c7
//  r0 [ 0000  00B5   0000   0000   0000   00B5   0000   0000 ]
//  r1 [ 00B5  0000   0000   0000   00B5   0000   0000   0000 ]
//  r2 [ 0000  0000   0000   FF4B   0000   0000   0000   FF4B ]
//  r3 [ 0000  0000   FF4B   0000   0000   0000   FF4B   0000 ]
//  r4 [ 0000  00B5   0000   0000   0000   FF4B   0000   0000 ]
//  r5 [ 00B5  0000   0000   0000   FF4B   0000   0000   0000 ]
//  r6 [ 0000  0000   0000   FF4B   0000   0000   0000   00B5 ]
//  r7 [ 0000  0000   FF4B   0000   0000   0000   00B5   0000 ]
//
//  Derivação (Q8: 1/√2 ≈ 0x00B5):
//    H⊗Z = (1/√2)·[[ 1,0, 1,0],[ 0,-1, 0,-1],[ 1,0,-1,0],[ 0,-1, 0,1]]
//    H⊗Z⊗X troca as colunas adjacentes de cada par (efeito de ⊗X)
// =============================================================================

`timescale 1ns/1ps

module tb_hzx_example;

    wire signed [15:0] result [0:7][0:7];

    hzx_example dut (.result(result));

    // Valores de referência em Q8
    localparam signed [15:0] PH   = 16'h005A;   // +90  (+1/√2 em Q7)
    localparam signed [15:0] NH   = 16'hFFA6;   // -90  (-1/√2 em Q7)
    localparam signed [15:0] ZERO = 16'h0000;

    reg signed [15:0] expected [0:7][0:7];

    integer r, c, errors;

    // ─── Tarefa: verifica um elemento ────────────────────────────────────────
    task check_element;
        input integer row, col;
        input signed [15:0] exp_val;
        reg signed [15:0] got;
        begin
            got = result[row][col];
            if (got !== exp_val) begin
                $display("  FALHA  result[%0d][%0d] = %4d  esperado %4d",
                         row, col, got, exp_val);
                errors = errors + 1;
            end
        end
    endtask

    // ─── Tarefa: imprime matriz 8×8 ──────────────────────────────────────────
    task print_matrix;
        input [127:0] label;   // string curta
        integer pr, pc;
        reg signed [15:0] val;
        begin
            $display("\n  %s", label);
            $display("       c0     c1     c2     c3     c4     c5     c6     c7");
            for (pr = 0; pr < 8; pr = pr + 1) begin
                $write("  r%0d [", pr);
                for (pc = 0; pc < 8; pc = pc + 1)
                    $write(" %04X ", result[pr][pc]);
                $write("]\n");
            end
        end
    endtask

    // ─── Processo principal ───────────────────────────────────────────────────
    initial begin
        errors = 0;

        // Inicializa referência com zeros
        for (r = 0; r < 8; r = r + 1)
            for (c = 0; c < 8; c = c + 1)
                expected[r][c] = ZERO;

        // Preenche posições não-nulas (ver cabeçalho)
        expected[0][1] = PH;  expected[0][5] = PH;
        expected[1][0] = PH;  expected[1][4] = PH;
        expected[2][3] = NH;  expected[2][7] = NH;
        expected[3][2] = NH;  expected[3][6] = NH;
        expected[4][1] = PH;  expected[4][5] = NH;
        expected[5][0] = PH;  expected[5][4] = NH;
        expected[6][3] = NH;  expected[6][7] = PH;
        expected[7][2] = NH;  expected[7][6] = PH;

        // Aguarda estabilização combinacional
        #20;

        $display("================================================================");
        $display("  Testbench: H ⊗ Z ⊗ X  —  kronecker_chain_3");
        $display("  Q7 decimal: +1/sqrt(2) ~ +90   -1/sqrt(2) ~ -90   0 = 0");
        $display("  Intervalo garantido: [-128, +127]");
        $display("================================================================");

        // Imprime referência em decimal com sinal
        $display("\n  Matriz esperada (decimal Q7):");
        $display("        c0    c1    c2    c3    c4    c5    c6    c7");
        for (r = 0; r < 8; r = r + 1) begin
            $write("  r%0d [", r);
            for (c = 0; c < 8; c = c + 1)
                $write(" %4d ", $signed(expected[r][c]));
            $write("]\n");
        end

        // Imprime DUT em decimal com sinal
        $display("\n  Matriz resultado do DUT (decimal Q7):");
        $display("        c0    c1    c2    c3    c4    c5    c6    c7");
        for (r = 0; r < 8; r = r + 1) begin
            $write("  r%0d [", r);
            for (c = 0; c < 8; c = c + 1)
                $write(" %4d ", $signed(result[r][c]));
            $write("]\n");
        end

        // Verificação elemento a elemento (64 comparações)
        $display("\n  Verificando 64 elementos...");
        for (r = 0; r < 8; r = r + 1)
            for (c = 0; c < 8; c = c + 1)
                check_element(r, c, expected[r][c]);

        // Resumo
        $display("\n================================================================");
        if (errors == 0)
            $display("  RESULTADO: PASSOU — todos os 64 elementos corretos.");
        else
            $display("  RESULTADO: FALHOU — %0d erro(s) encontrado(s).", errors);
        $display("================================================================\n");

        $finish;
    end

endmodule