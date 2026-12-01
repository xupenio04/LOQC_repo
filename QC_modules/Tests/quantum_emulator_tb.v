`timescale 1ns / 1ps

// =============================================================
//  tb_quantum_emulator_top.v
//
//  Testa o quantum_emulator com o programa padrão:
//    0: COMPUTE  H⊗I    |00⟩ → (|00⟩ + |10⟩)/√2
//    1: COMPUTE  CNOT   → Bell state (|00⟩ + |11⟩)/√2
//    2: COMPUTE  I⊗X    → (|01⟩ + |10⟩)/√2
//    3: MEASURE  qubit 0
//
//  Verificações:
//    - Após cada STORE, imprime o estado quântico
//    - Verifica que done sobe após a última instrução
//    - Verifica que measurement_valid pulsa exatamente uma vez
//    - Verifica que o estado nunca é todo zero após COMPUTE
// =============================================================

module tb_quantum_emulator_top;

    // ── Sinais do DUT ─────────────────────────────────────────
    reg         clk;
    reg         rst;
    reg         en;
    reg  [1:0]  qubit_index;

    wire [15:0] state_out [0:3];
    wire        measurement_result;
    wire        measurement_valid;
    wire        done;

    // ── Contadores de verificação ─────────────────────────────
    integer measure_pulses;
    integer instructions_executed;
    integer errors;

    // ── Clock 10 ns ───────────────────────────────────────────
    initial clk = 0;
    always  #5 clk = ~clk;

    // ── DUT ───────────────────────────────────────────────────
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

    // ── Task: imprime estado ──────────────────────────────────
    task print_state;
        input [8*32-1:0] label;
        real r0, i0, r1, i1, r2, i2, r3, i3;
        begin
            r0 = $signed(state_out[0][15:8]) / 127.0;
            i0 = $signed(state_out[0][7:0])  / 127.0;
            r1 = $signed(state_out[1][15:8]) / 127.0;
            i1 = $signed(state_out[1][7:0])  / 127.0;
            r2 = $signed(state_out[2][15:8]) / 127.0;
            i2 = $signed(state_out[2][7:0])  / 127.0;
            r3 = $signed(state_out[3][15:8]) / 127.0;
            i3 = $signed(state_out[3][7:0])  / 127.0;
            $display("[%0t] %s", $time, label);
            $display("  |00> real=%0.3f imag=%0.3f", r0, i0);
            $display("  |01> real=%0.3f imag=%0.3f", r1, i1);
            $display("  |10> real=%0.3f imag=%0.3f", r2, i2);
            $display("  |11> real=%0.3f imag=%0.3f", r3, i3);
        end
    endtask

    // ── Task: verifica que estado não é zero ──────────────────
    task check_nonzero_state;
        input [8*32-1:0] label;
        begin
            if (state_out[0] == 0 && state_out[1] == 0 &&
                state_out[2] == 0 && state_out[3] == 0) begin
                $display("ERRO [%0t] %s: estado todo zero após COMPUTE", $time, label);
                errors = errors + 1;
            end
        end
    endtask

    // ── Estímulo principal ────────────────────────────────────
    integer cycle;

    initial begin
        $dumpfile("tb_quantum_emulator_top.vcd");
        $dumpvars(0, tb_quantum_emulator_top);

        errors                = 0;
        measure_pulses        = 0;
        instructions_executed = 0;
        qubit_index           = 2'd0;
        en                    = 0;
        rst                   = 1;

        // Reset por 3 ciclos
        repeat(3) @(posedge clk); #1;
        rst = 0;

        // Verifica estado inicial |00⟩: deve ser {7F,00,00,00,00,00,00,00}
        @(posedge clk); #1;
        if (state_out[0] !== 16'h7F00 || state_out[1] !== 16'h0000 ||
            state_out[2] !== 16'h0000 || state_out[3] !== 16'h0000) begin
            $display("ERRO: estado inicial não é |00⟩");
            $display("  state_out[0]=%h (esperado 7F00)", state_out[0]);
            errors = errors + 1;
        end else begin
            $display("[%0t] OK: estado inicial |00>", $time);
        end

        print_state("INIT");

        // Habilita execução
        @(posedge clk); #1;
        en = 1;

        // Monitora cada ciclo até done
        cycle = 0;
        while (!done) begin
            @(posedge clk); #1;
            cycle = cycle + 1;

            // Captura pulso de measurement_valid
           // Fora do initial — monitora o pulso de forma assíncrona
            always @(posedge clk) begin
                if (measurement_valid) begin
                    measure_pulses = measure_pulses + 1;
                    $display("[%0t] MEASURE: resultado=%0b qubit_index=%0d",
                            $time, measurement_result, qubit_index);
                    print_state("Estado após MEASURE");  // se quiser manter o print aqui
                end
            end

            // Imprime estado a cada STORE (ciclo 3, 6, 9, 12...)
            // FETCH=1, EXEC=2, STORE=3 → estado atualizado no 3º ciclo de cada instrução
            if (cycle % 3 == 0) begin
                instructions_executed = instructions_executed + 1;
                case (instructions_executed)
                    1: begin
                        $display("\n[%0t] Instrução 1: H⊗I", $time);
                        print_state("Após H⊗I");
                        check_nonzero_state("H⊗I");
                        // Esperado: |00⟩ e |10⟩ com amplitude ≈ 0.707
                        // real[0] e real[2] devem ser não-zero, [1] e [3] devem ser zero
                        if (state_out[1] !== 16'h0000 || state_out[3] !== 16'h0000) begin
                            $display("AVISO: amplitudes |01> e |11> deveriam ser ~zero após H⊗I");
                        end
                    end
                    2: begin
                        $display("\n[%0t] Instrução 2: CNOT", $time);
                        print_state("Após CNOT");
                        check_nonzero_state("CNOT");
                        // Bell state: |00⟩ e |11⟩ com amplitude ≈ 0.707
                        if (state_out[1] !== 16'h0000 || state_out[2] !== 16'h0000) begin
                            $display("AVISO: amplitudes |01> e |10> deveriam ser ~zero após CNOT (Bell state)");
                        end
                    end
                    3: begin
                        $display("\n[%0t] Instrução 3: I⊗X", $time);
                        print_state("Após I⊗X");
                        check_nonzero_state("I⊗X");
                    end
                    4: begin
                        $display("\n[%0t] Instrução 4: MEASURE qubit 0", $time);
                    end
                endcase
            end
        end

        // ── Verificações finais ───────────────────────────────
        $display("\n=== Verificações finais ===");

        // done deve estar alto
        if (done) begin
            $display("OK: done=1 após %0d ciclos", cycle);
        end else begin
            $display("ERRO: done nunca subiu");
            errors = errors + 1;
        end

        // measurement_valid deve ter pulsado exatamente 1 vez (1 MEASURE no programa)
        if (measure_pulses == 1) begin
            $display("OK: measurement_valid pulsou exatamente 1 vez");
        end else begin
            $display("ERRO: measurement_valid pulsou %0d vezes (esperado 1)", measure_pulses);
            errors = errors + 1;
        end

        // Estado após MEASURE não deve ser todo zero (colapso normaliza)
        if (state_out[0] == 0 && state_out[1] == 0 &&
            state_out[2] == 0 && state_out[3] == 0) begin
            $display("ERRO: estado todo zero após MEASURE");
            errors = errors + 1;
        end else begin
            $display("OK: estado não-zero após MEASURE");
        end

        print_state("FINAL");

        // Testa retorno ao IDLE: baixa en e verifica que done cai
        en = 0;
        repeat(3) @(posedge clk); #1;
        if (!done) begin
            $display("OK: done voltou a 0 após en=0");
        end else begin
            $display("AVISO: done ainda em 1 após en=0 (FSM pode não ter voltado ao IDLE)");
        end

        // ── Resultado final ───────────────────────────────────
        $display("\n=== Resultado: %0d erro(s) ===\n", errors);

        #20;
        $finish;
    end

    // ── Watchdog ──────────────────────────────────────────────
    initial begin
        #5000;
        $display("TIMEOUT: simulação excedeu 5000 ns");
        $finish;
    end

endmodule