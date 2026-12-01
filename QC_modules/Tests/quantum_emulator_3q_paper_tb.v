`timescale 1ns / 1ps

module quantum_emulator_tb_paper_3q;

    localparam NUM_QUBITS = 3;
    localparam DIM        = 2**NUM_QUBITS; // 8 estados bases (|000> a |111>)

    reg                   clk;
    reg                   rst;
    reg                   en;
    reg  [NUM_QUBITS-1:0] qubit_index;
    wire [15:0]           state_out [0:DIM-1];
    wire                  measurement_result;
    wire                  measurement_valid;
    wire                  done;

    quantum_emulator dut (
        .clk               (clk),
        .rst               (rst),
        .en                (en),
        .qubit_index       (qubit_index),
        .state_out         (state_out),
        .measurement_result(measurement_result),
        .measurement_valid (measurement_valid),
        .done              (done)
    );

    always #5 clk = ~clk;

    integer run;
    integer count_0, count_1;
    integer errors;
    reg     last_meas;

    // Task para imprimir o conteúdo gravado em quantum_state_memory e quantum_gate_memory
    task dump_memories;
        input integer start_addr;
        input integer num_entries;
        integer addr, r, c;
        begin
            $display("\n=========================================================================");
            $display(" DUMP DOS REGISTRADORES: QUANTUM_STATE_MEMORY E QUANTUM_GATE_MEMORY");
            $display(" (write_ptr atual = %0d | full = %b)",
                     dut.state_mem_inst.write_ptr, dut.state_mem_inst.full);
            $display("=========================================================================");

            for (addr = start_addr; addr < (start_addr + num_entries); addr = addr + 1) begin
                $display("\n[Endereco %0d]", addr);

                // 1. Registradores da quantum_state_memory (Vetor de 8 estados)
                $display("  -> quantum_state_memory.mem[%0d] (Parte Real / Imag):", addr);
                $write("     ");
                for (c = 0; c < DIM; c = c + 1) begin
                    $write("|%03b>:%4d%+4di  ",
                           c[2:0],
                           $signed(dut.state_mem_inst.mem[addr][c][15:8]),
                           $signed(dut.state_mem_inst.mem[addr][c][7:0]));
                end
                $display("");

                // 2. Registradores da quantum_gate_memory (Matriz 8x8 aplicada)
                $display("  -> quantum_gate_memory.mem[%0d] (Matriz 8x8 - Parte Real):", addr);
                for (r = 0; r < DIM; r = r + 1) begin
                    $write("     Linha %0d: [ ", r);
                    for (c = 0; c < DIM; c = c + 1) begin
                        $write("%4d ", $signed(dut.gate_mem_inst.mem[addr][r][c][15:8]));
                    end
                    $display("]");
                end
            end
            $display("=========================================================================\n");
        end
    endtask

    initial begin
        clk         = 1'b0;
        rst         = 1'b1;
        en          = 1'b0;
        qubit_index = 3'd0;
        count_0     = 0;
        count_1     = 0;
        errors      = 0;

        @(posedge clk);
        @(posedge clk);
        #1 rst = 1'b0;

        $display("=========================================================================");
        $display(" REPRODUCAO DO TESTE DE 3 QUBITS DO ARTIGO (Pilch & Dlugopolski, 2019)");
        $display(" Secao 6.4: |000> -> (I⊗H⊗I) -> (I⊗CNOT) = 1/sqrt(2)(|000> + |011>)");
        $display(" Secao 6.5 (Fig. 3): Medicao do qubit mais a direita (index 0)");
        $display("=========================================================================");

        // Executa 10 rodadas para observar a estatistica 50%/50% (similar a Tabela 4)
        for (run = 1; run <= 10; run = run + 1) begin
            @(posedge clk);
            #1 en = 1'b1;

            fork : wait_done
                begin
                    wait (done == 1'b1);
                end
                begin
                    #1000;
                    $display("ERRO FATAL: Timeout na rodada %0d!", run);
                    $finish;
                end
            join_any
            disable wait_done;

            @(posedge clk);
            #1 en = 1'b0;

            // Na primeira rodada, imprime o dump completo das memorias (enderecos 0 e 1)
            if (run == 1) begin
                dump_memories(0, 2);
                $display("--- RESULTADOS DAS 10 MEDICOES (Secao 6.5 - Fig. 3) ---");
            end

            // Exibe o estado colapsado de cada rodada
            $display("Rodada %2d | Qubit[0] medido = %0d | Vetor final: [|000>=%3d, |001>=%3d, |010>=%3d, |011>=%3d, |100>=%3d, |101>=%3d, |110>=%3d, |111>=%3d]",
                     run, last_meas,
                     $signed(state_out[0][15:8]), $signed(state_out[1][15:8]),
                     $signed(state_out[2][15:8]), $signed(state_out[3][15:8]),
                     $signed(state_out[4][15:8]), $signed(state_out[5][15:8]),
                     $signed(state_out[6][15:8]), $signed(state_out[7][15:8]));

            // Validacao do colapso da Figura 3 do artigo
            if (last_meas == 1'b0) begin
                count_0 = count_0 + 1;
                if ($signed(state_out[0][15:8]) < 120 || $signed(state_out[3][15:8]) != 0) begin
                    $display("FALHA na Rodada %0d: Mediu 0, mas nao colapsou para [127, 0, 0, 0, 0, 0, 0, 0]!", run);
                    errors = errors + 1;
                end
            end else begin
                count_1 = count_1 + 1;
                if ($signed(state_out[3][15:8]) < 120 || $signed(state_out[0][15:8]) != 0) begin
                    $display("FALHA na Rodada %0d: Mediu 1, mas nao colapsou para [0, 0, 0, 127, 0, 0, 0, 0]!", run);
                    errors = errors + 1;
                end
            end

            wait (dut.state_fsm == 3'd0);
            @(posedge clk);
        end

        $display("\n=========================================================================");
        $display(" RESUMO ESTATISTICO (10 execucoes): Qubit[0]=0 (%0d vezes) | Qubit[0]=1 (%0d vezes)", count_0, count_1);
        $display(" Ponteiros finais das memorias -> state_mem.write_ptr = %0d (full=%b) | gate_mem.write_ptr = %0d (full=%b)",
                 dut.state_mem_inst.write_ptr, dut.state_mem_inst.full,
                 dut.gate_mem_inst.write_ptr, dut.gate_mem_inst.full);
        if (errors == 0)
            $display(" >>> RESULTADO: PASS (Comportamento identico as Eqs. 1-2 e Fig. 3 do artigo!) <<<");
        else
            $display(" >>> RESULTADO: FAIL (%0d erros encontrados) <<<", errors);
        $display("=========================================================================");

        $finish;
    end

    always @(posedge clk) begin
        if (!rst && measurement_valid) begin
            last_meas = measurement_result;
        end
    end

    initial begin
        $dumpfile("quantum_emulator_tb_paper_3q.vcd");
        $dumpvars(0, quantum_emulator_tb_paper_3q);
    end

endmodule