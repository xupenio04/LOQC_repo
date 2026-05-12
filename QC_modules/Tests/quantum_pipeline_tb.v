`timescale 1ns/1ps

module quantum_pipeline_tb;

    parameter NUM_QUBITS = 2;
    parameter N_STATES   = 2**NUM_QUBITS;  // 4 estados

    reg        clk, rst, en;
    reg  [15:0] state_in [0:N_STATES-1];
    reg  [NUM_QUBITS-1:0] qubit_index;
    wire [15:0] state_out [0:N_STATES-1];

    quantum_pipeline #(.NUM_QUBITS(NUM_QUBITS)) dut (
        .clk        (clk),
        .rst        (rst),
        .en         (en),
        .state_in   (state_in),
        .qubit_index(qubit_index),
        .state_out  (state_out)
    );

    // Clock: período de 10ns
    always #5 clk = ~clk;

    task reset_states;
        integer k;
    begin
        for (k = 0; k < N_STATES; k = k + 1)
            state_in[k] = 16'h0000;
    end
    endtask

 task show_state;
    input [127:0] label;
begin
    $display("  [%s]  random=%5d  result=%0d  P(0)=%3d/128  P(1)=%3d/128",
        label,
        dut.random_number,
        dut.measurement_result,
        dut.prob_zero,
        dut.prob_one);
    $display("    |00> real=%4d imag=%4d",
        $signed(state_out[0][15:8]), $signed(state_out[0][7:0]));
    $display("    |01> real=%4d imag=%4d",
        $signed(state_out[1][15:8]), $signed(state_out[1][7:0]));
    $display("    |10> real=%4d imag=%4d",
        $signed(state_out[2][15:8]), $signed(state_out[2][7:0]));
    $display("    |11> real=%4d imag=%4d",
        $signed(state_out[3][15:8]), $signed(state_out[3][7:0]));
end
endtask

    // Avança N ciclos e mostra o estado a cada ciclo
    task run_cycles;
        input integer n;
        input [NUM_QUBITS-1:0] qidx;
        input [127:0] label;
        integer c;
    begin
        qubit_index = qidx;
        for (c = 0; c < n; c = c + 1) begin
            @(posedge clk); #1;
            $display("  ciclo %0d — qubit_index=%0d", c+1, qidx);
            show_state(label);
        end
    end
    endtask

    initial begin
        clk = 0; rst = 1; en = 0;
        reset_states;
        qubit_index = 0;

        // Reset por 2 ciclos (conforme nota do módulo)
        @(posedge clk); @(posedge clk);
        rst = 0;
        en  = 1;

        // --------------------------------------------------
        // Caso 1: superposição uniforme |+>|+>
        // Todos os estados com amplitude igual
        // Cada qubit deve ter ~50% de chance de colapsar para 0 ou 1
        // O LFSR decide — rodamos 4 ciclos para ver variação
        // --------------------------------------------------
        $display("==========================================");
        $display(" Caso 1: superposicao uniforme |+>|+>");
        $display(" Esperado: colapso aleatorio a cada ciclo");
        $display("==========================================");
        reset_states;
        state_in[0] = {8'sd64, 8'sd0};  // |00>
        state_in[1] = {8'sd64, 8'sd0};  // |01>
        state_in[2] = {8'sd64, 8'sd0};  // |10>
        state_in[3] = {8'sd64, 8'sd0};  // |11>

        run_cycles(4, 0, "uniforme q[0]");

        // --------------------------------------------------
        // Caso 2: estado de Bell |00> + |11>
        // medir qubit[0]: 50% colapsa para |00>, 50% para |11>
        // --------------------------------------------------
        $display("==========================================");
        $display(" Caso 2: Bell |00>+|11>, medir qubit[0]");
        $display(" Esperado: ou |00> ou |11> normalizado");
        $display("==========================================");
        reset_states;
        state_in[0] = {8'sd90, 8'sd0};  // |00>
        state_in[3] = {8'sd90, 8'sd0};  // |11>

        run_cycles(4, 0, "Bell q[0]");

        // --------------------------------------------------
        // Caso 3: estado puro |10>
        // medir qubit[1]=1: resultado determinístico
        // state_out deve sempre ser |10> normalizado
        // --------------------------------------------------
        $display("==========================================");
        $display(" Caso 3: puro |10>, medir qubit[1]");
        $display(" Esperado: sempre |10> com real=127");
        $display("==========================================");
        reset_states;
        state_in[2] = {8'sd90, 8'sd0};  // |10>

        run_cycles(4, 1, "puro |10> q[1]");

        // --------------------------------------------------
        // Caso 4: estado puro |01>
        // medir qubit[0]=1: resultado determinístico
        // state_out deve sempre ser |01> normalizado
        // --------------------------------------------------
        $display("==========================================");
        $display(" Caso 4: puro |01>, medir qubit[0]");
        $display(" Esperado: sempre |01> com real=127");
        $display("==========================================");
        reset_states;
        state_in[1] = {8'sd90, 8'sd0};  // |01>

        run_cycles(4, 0, "puro |01> q[0]");

        $display("==========================================");
        $finish;
    end

    initial begin
        $dumpfile("quantum_pipeline_tb.vcd");
        $dumpvars(0, quantum_pipeline_tb);
    end

endmodule