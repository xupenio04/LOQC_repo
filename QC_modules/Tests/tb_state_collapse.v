`timescale 1ns/1ps

module state_collapse_tb;

    parameter NUM_QUBITS = 2;
    parameter N_STATES   = 2**NUM_QUBITS;  // 4 estados

    reg  [15:0] state_in [0:N_STATES-1];
    reg  [NUM_QUBITS-1:0] qubit_index;
    reg  measurement_result;
    wire [15:0] state_out [0:N_STATES-1];

    state_collapse #(.NUM_QUBITS(NUM_QUBITS)) dut (
        .state_in            (state_in),
        .qubit_index         (qubit_index),
        .measurement_result  (measurement_result),
        .state_out_normalized(state_out)
    );

    task reset_states;
        integer k;
    begin
        for (k = 0; k < N_STATES; k = k + 1)
            state_in[k] = 16'h0000;
    end
    endtask

    // Mostra os 4 estados de saída
    task show_result;
        input [127:0] label;
    begin
        $display("  [%s]", label);
        $display("    |00>: real=%4d imag=%4d",
            $signed(state_out[0][15:8]), $signed(state_out[0][7:0]));
        $display("    |01>: real=%4d imag=%4d",
            $signed(state_out[1][15:8]), $signed(state_out[1][7:0]));
        $display("    |10>: real=%4d imag=%4d",
            $signed(state_out[2][15:8]), $signed(state_out[2][7:0]));
        $display("    |11>: real=%4d imag=%4d",
            $signed(state_out[3][15:8]), $signed(state_out[3][7:0]));
    end
    endtask

    // Verifica se um estado específico foi zerado ou não
    task check_state;
        input integer idx;
        input expect_zero;    // 1 = esperamos zero, 0 = esperamos não-zero
        input [127:0] label;
    begin
        if (expect_zero) begin
            if (state_out[idx] === 16'h0000)
                $display("    CHECK |%0d>: zerado        OK", idx);
            else
                $display("    CHECK |%0d>: NAO zerado    ERRO (got %h)", idx, state_out[idx]);
        end else begin
            if (state_out[idx] !== 16'h0000)
                $display("    CHECK |%0d>: nao-zero      OK", idx);
            else
                $display("    CHECK |%0d>: deveria ser nao-zero  ERRO", idx);
        end
    end
    endtask

    initial begin
        $display("==========================================================");
        $display(" Testbench state_collapse  NUM_QUBITS=%0d", NUM_QUBITS);
        $display(" Formato estado: [15:8]=real  [7:0]=imag");
        $display("==========================================================");

        // --------------------------------------------------
        // Caso 1: superposição uniforme, medir qubit[0]=0
        // |00> |01> |10> |11> com amplitude igual (64,0)
        // qubit[0]=0 → mantém |00> e |10>, zera |01> e |11>
        // --------------------------------------------------
        $display("--- Caso 1: uniforme, medir qubit[0]=0 ---");
        reset_states;
        state_in[0] = {8'sd64, 8'sd0};  // |00>
        state_in[1] = {8'sd64, 8'sd0};  // |01>
        state_in[2] = {8'sd64, 8'sd0};  // |10>
        state_in[3] = {8'sd64, 8'sd0};  // |11>
        qubit_index = 0; measurement_result = 0; #10;
        show_result("apos colapso");
        check_state(0, 0, "");  // |00> mantido
        check_state(1, 1, "");  // |01> zerado
        check_state(2, 0, "");  // |10> mantido
        check_state(3, 1, "");  // |11> zerado

        // --------------------------------------------------
        // Caso 2: mesma superposição, medir qubit[0]=1
        // mantém |01> e |11>, zera |00> e |10>
        // --------------------------------------------------
        $display("--- Caso 2: uniforme, medir qubit[0]=1 ---");
        reset_states;
        state_in[0] = {8'sd64, 8'sd0};
        state_in[1] = {8'sd64, 8'sd0};
        state_in[2] = {8'sd64, 8'sd0};
        state_in[3] = {8'sd64, 8'sd0};
        qubit_index = 0; measurement_result = 1; #10;
        show_result("apos colapso");
        check_state(0, 1, "");  // |00> zerado
        check_state(1, 0, "");  // |01> mantido
        check_state(2, 1, "");  // |10> zerado
        check_state(3, 0, "");  // |11> mantido

        // --------------------------------------------------
        // Caso 3: superposição uniforme, medir qubit[1]=0
        // qubit[1]=0 → mantém |00> e |01>, zera |10> e |11>
        // --------------------------------------------------
        $display("--- Caso 3: uniforme, medir qubit[1]=0 ---");
        reset_states;
        state_in[0] = {8'sd64, 8'sd0};
        state_in[1] = {8'sd64, 8'sd0};
        state_in[2] = {8'sd64, 8'sd0};
        state_in[3] = {8'sd64, 8'sd0};
        qubit_index = 1; measurement_result = 0; #10;
        show_result("apos colapso");
        check_state(0, 0, "");  // |00> mantido
        check_state(1, 0, "");  // |01> mantido
        check_state(2, 1, "");  // |10> zerado
        check_state(3, 1, "");  // |11> zerado

        // --------------------------------------------------
        // Caso 4: estado de Bell |00>+|11>
        // medir qubit[0]=0 → só |00> sobrevive
        // após normalização: |00> deve ter amplitude máxima
        // --------------------------------------------------
        $display("--- Caso 4: Bell |00>+|11>, medir qubit[0]=0 ---");
        reset_states;
        state_in[0] = {8'sd90, 8'sd0};  // |00>
        state_in[3] = {8'sd90, 8'sd0};  // |11>
        qubit_index = 0; measurement_result = 0; #10;
        show_result("apos colapso e normalizacao");
        check_state(0, 0, "");  // |00> mantido e normalizado
        check_state(1, 1, "");  // |01> zerado
        check_state(2, 1, "");  // |10> zerado
        check_state(3, 1, "");  // |11> zerado

        // --------------------------------------------------
        // Caso 5: Bell |00>+|11>, medir qubit[0]=1
        // só |11> sobrevive, normalizado
        // --------------------------------------------------
        $display("--- Caso 5: Bell |00>+|11>, medir qubit[0]=1 ---");
        reset_states;
        state_in[0] = {8'sd90, 8'sd0};
        state_in[3] = {8'sd90, 8'sd0};
        qubit_index = 0; measurement_result = 1; #10;
        show_result("apos colapso e normalizacao");
        check_state(0, 1, "");  // |00> zerado
        check_state(1, 1, "");  // |01> zerado
        check_state(2, 1, "");  // |10> zerado
        check_state(3, 0, "");  // |11> mantido e normalizado

        // --------------------------------------------------
        // Caso 6: estado puro |10>, medir qubit[1]=1
        // já está colapsado — deve manter |10> normalizado
        // --------------------------------------------------
        $display("--- Caso 6: puro |10>, medir qubit[1]=1 ---");
        reset_states;
        state_in[2] = {8'sd64, 8'sd0};  // |10>
        qubit_index = 1; measurement_result = 1; #10;
        show_result("apos colapso e normalizacao");
        check_state(0, 1, "");
        check_state(1, 1, "");
        check_state(2, 0, "");  // |10> mantido
        check_state(3, 1, "");

        $display("==========================================================");
        $finish;
    end

endmodule