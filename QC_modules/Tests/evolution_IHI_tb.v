
`timescale 1ns/1ps

module tb_ihi_state;

    // ─── Constantes Q7 ───────────────────────────────────────────────────────
    localparam signed [15:0] P1   = 16'h007F;   // +1.0  = +128
    localparam signed [15:0] N1   = 16'hFF80;   // -1.0  = -128
    localparam signed [15:0] PH   = 16'h005B;   // +1/√2 ≈ +91
    localparam signed [15:0] NH   = 16'hFFA5;   // -1/√2 ≈ -91
    localparam signed [15:0] ZR   = 16'h0000;   //  0.0  =   0

    // ─── Portas: I, H, I ─────────────────────────────────────────────────────
    wire signed [15:0] gate_i1 [0:1][0:1];   // I (primeiro qubit)
    wire signed [15:0] gate_h  [0:1][0:1];   // H (segundo qubit)
    wire signed [15:0] gate_i2 [0:1][0:1];   // I (terceiro qubit)

    // I = [[1,0],[0,1]]
    assign gate_i1[0][0] = P1; assign gate_i1[0][1] = ZR;
    assign gate_i1[1][0] = ZR; assign gate_i1[1][1] = P1;

    // H = (1/√2)·[[1,1],[1,-1]]
    assign gate_h[0][0] = PH;  assign gate_h[0][1] = PH;
    assign gate_h[1][0] = PH;  assign gate_h[1][1] = NH;

    // I = [[1,0],[0,1]]
    assign gate_i2[0][0] = P1; assign gate_i2[0][1] = ZR;
    assign gate_i2[1][0] = ZR; assign gate_i2[1][1] = P1;

    // ─── Kronecker: I ⊗ H ⊗ I → matriz 8×8 ──────────────────────────────────
    wire signed [15:0] ihi [0:7][0:7];

    kronecker_chain_3 u_ihi (
        .gate_a(gate_i1),
        .gate_b(gate_h),
        .gate_c(gate_i2),
        .result(ihi)
    );

    // ─── Estado inicial |000⟩ em Q7 ──────────────────────────────────────────
    //   |000⟩ = [1, 0, 0, 0, 0, 0, 0, 0]
    //   Em Q7: [128, 0, 0, 0, 0, 0, 0, 0]
    reg signed [15:0] state [0:7];

    // ─── Estado final: new_state = IHI × state (produto matriz-vetor Q7) ─────
    //   new_state[i] = Σ_j ( ihi[i][j] × state[j] ) >>> 7
    wire signed [31:0] acc [0:7];   // acumulador 32 bits por linha
    wire signed [15:0] new_state [0:7];

    genvar gi, gj;
    generate
        for (gi = 0; gi < 8; gi = gi + 1) begin : gen_row
            // Soma parcial de cada coluna
            assign acc[gi] =
                (ihi[gi][0] * $signed(state[0])) +
                (ihi[gi][1] * $signed(state[1])) +
                (ihi[gi][2] * $signed(state[2])) +
                (ihi[gi][3] * $signed(state[3])) +
                (ihi[gi][4] * $signed(state[4])) +
                (ihi[gi][5] * $signed(state[5])) +
                (ihi[gi][6] * $signed(state[6])) +
                (ihi[gi][7] * $signed(state[7]));
            // Shift Q7 → resultado em Q7
            assign new_state[gi] = acc[gi] >>> 7;
        end
    endgenerate

    // ─── Variáveis auxiliares ─────────────────────────────────────────────────
    integer r, c, errors;

    // (impressão do estado feita inline no processo principal)

    // ─── Processo principal ───────────────────────────────────────────────────
    initial begin
        errors = 0;

        // Estado inicial |000⟩ em Q7
        state[0] = P1;   // |000⟩ amplitude = 1.0 → 128
        state[1] = ZR;
        state[2] = ZR;
        state[3] = ZR;
        state[4] = ZR;
        state[5] = ZR;
        state[6] = ZR;
        state[7] = ZR;

        // Aguarda estabilização combinacional
        #20;

        $display("================================================================");
        $display("  Testbench: (I x H x I) |000>");
        $display("  Q7: 1.0 = 128   1/sqrt(2) ~ 91   -1/sqrt(2) ~ -91");
        $display("================================================================");

        // Imprime a matriz I x H x I calculada pelo DUT
        begin : print_ihi
            integer pr, pc;
            $display("\n  Matriz I x H x I (calculada pelo kronecker_chain_3):");
            $display("        c0    c1    c2    c3    c4    c5    c6    c7");
            for (pr = 0; pr < 8; pr = pr + 1) begin
                $write("  r%0d [", pr);
                for (pc = 0; pc < 8; pc = pc + 1)
                    $write(" %4d ", $signed(ihi[pr][pc]));
                $write("]\n");
            end
        end

        // Imprime o estado inicial inline
        $display("\n  Estado inicial |000> em Q7:");
        $write("  [ ");
        for (r = 0; r < 8; r = r + 1)
            $write("%4d ", $signed(state[r]));
        $display("]");
        $display("  Mapeamento de indices:");
        $display("   idx 0 = |000>   idx 1 = |001>   idx 2 = |010>   idx 3 = |011>");
        $display("   idx 4 = |100>   idx 5 = |101>   idx 6 = |110>   idx 7 = |111>");

        // Imprime o estado final
        $display("\n  Estado final new_state = (IxHxI)|000> em Q7:");
        $write("  [ ");
        for (r = 0; r < 8; r = r + 1)
            $write("%4d ", $signed(new_state[r]));
        $display("]");
        $display("  Mapeamento de indices:");
        $display("   idx 0 = |000>   idx 1 = |001>   idx 2 = |010>   idx 3 = |011>");
        $display("   idx 4 = |100>   idx 5 = |101>   idx 6 = |110>   idx 7 = |111>");

        // ─── Verificação ─────────────────────────────────────────────────────
        //  Esperado: new_state[0]=91, new_state[2]=91, demais=0
        //  (I⊗H⊗I)|000⟩ = (1/√2)|000⟩ + (1/√2)|010⟩
        $display("\n  Verificando resultado...");
        $display("  Esperado: (1/sqrt2)|000> + (1/sqrt2)|010>");
        $display("  Em Q7:    new_state[0]=91  new_state[2]=91  demais=0");

        // new_state[0] deve ser +91
        if ($signed(new_state[0]) !== 16'sd91) begin
            $display("  FALHA  new_state[0] = %0d  esperado 91", $signed(new_state[0]));
            errors = errors + 1;
        end
        // new_state[2] deve ser +91
        if ($signed(new_state[2]) !== 16'sd91) begin
            $display("  FALHA  new_state[2] = %0d  esperado 91", $signed(new_state[2]));
            errors = errors + 1;
        end
        // demais devem ser 0
        for (r = 0; r < 8; r = r + 1) begin
            if (r == 0 || r == 2) // já verificados
                ;
            else if ($signed(new_state[r]) !== 16'sd0) begin
                $display("  FALHA  new_state[%0d] = %0d  esperado 0", r, $signed(new_state[r]));
                errors = errors + 1;
            end
        end

        // ─── Interpretação física ─────────────────────────────────────────────
        $display("\n  Interpretacao fisica (amplitude / 128):");
        begin : phys
            reg [2:0] idx;
            reg [23:0] state_name [0:7];
            // nomes fixos para evitar %b de 32 bits
            state_name[0] = "000"; state_name[1] = "001";
            state_name[2] = "010"; state_name[3] = "011";
            state_name[4] = "100"; state_name[5] = "101";
            state_name[6] = "110"; state_name[7] = "111";
            for (r = 0; r < 8; r = r + 1) begin
                if ($signed(new_state[r]) !== 16'sd0)
                    $display("  |%s>  amplitude ~ %0d/128 ~ %.4f",
                             state_name[r],
                             $signed(new_state[r]),
                             $itor($signed(new_state[r])) / 128.0);
            end
        end

        // ─── Resumo ───────────────────────────────────────────────────────────
        $display("\n================================================================");
        if (errors == 0)
            $display("  RESULTADO: PASSOU -- estado final correto.");
        else
            $display("  RESULTADO: FALHOU -- %0d erro(s) encontrado(s).", errors);
        $display("================================================================\n");

        $finish;
    end

endmodule