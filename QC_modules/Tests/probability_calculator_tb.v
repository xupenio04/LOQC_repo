`timescale 1ns/1ps

module probability_calculator_tb;

    parameter NUM_QUBITS = 2;
    parameter N_STATES   = 2**NUM_QUBITS;  // 4 estados

    reg  [15:0] state_in [0:N_STATES-1];
    reg  [NUM_QUBITS-1:0] qubit_index;
    wire [15:0] prob_zero;
    wire [15:0] prob_one;

    probability_calculator #(.NUM_QUBITS(NUM_QUBITS)) dut (
        .state_in    (state_in),
        .qubit_index (qubit_index),
        .prob_zero   (prob_zero),
        .prob_one    (prob_one)
    );

    // Zera todos os estados
    task reset_states;
        integer k;
    begin
        for (k = 0; k < N_STATES; k = k + 1)
            state_in[k] = 16'h0000;
    end
    endtask

    // Aplica e mostra resultado
    // exp_zero e exp_one em escala Q8 (128 = 100%)
    task apply;
        input [NUM_QUBITS-1:0] qidx;
        input [15]             exp_zero;
        input [15:0]           exp_one;
        input [127:0]          label;
    begin
        qubit_index = qidx;
        #10;
        $display("[%s]  qubit=%0d | P(0)=%3d/128 P(1)=%3d/128 (esp %3d/%3d) | %s",
            label, qidx,
            prob_zero, prob_one,
            exp_zero, exp_one,
            (prob_zero === exp_zero && prob_one === exp_one) ? "OK" : "ERRO");
    end
    endtask

    initial begin
        $display("============================================================");
        $display(" Testbench probability_calculator  NUM_QUBITS=%0d", NUM_QUBITS);
        $display(" Escala Q8: 128 = 100%,  64 = 50%,  0 = 0%");
        $display("============================================================");

        // ----------------------------------------------------
        // Caso 1: |00> puro  → qubit[0]=0 com 100%, qubit[1]=0 com 100%
        // state_in[0]=(90,0), demais zero
        // índice:  i=0 → bits "00"
        // ----------------------------------------------------
        $display("--- Caso 1: estado puro |00> ---");
        reset_states;
        state_in[0] = {8'sd90, 8'sd0};   // |00>

        apply(0, 128,   0, "|00> qubit[0]");  // qubit[0]=0 → 100%
        apply(1, 128,   0, "|00> qubit[1]");  // qubit[1]=0 → 100%

        // ----------------------------------------------------
        // Caso 2: |11> puro  → qubit[0]=1 com 100%, qubit[1]=1 com 100%
        // state_in[3]=(90,0), demais zero
        // índice:  i=3 → bits "11"
        // ----------------------------------------------------
        $display("--- Caso 2: estado puro |11> ---");
        reset_states;
        state_in[3] = {8'sd90, 8'sd0};   // |11>

        apply(0,   0, 128, "|11> qubit[0]");  // qubit[0]=1 → 100%
        apply(1,   0, 128, "|11> qubit[1]");  // qubit[1]=1 → 100%

        // ----------------------------------------------------
        // Caso 3: |10> puro → qubit[0]=0, qubit[1]=1
        // state_in[2]=(90,0)
        // índice:  i=2 → bits "10"
        // ----------------------------------------------------
        $display("--- Caso 3: estado puro |10> ---");
        reset_states;
        state_in[2] = {8'sd90, 8'sd0};   // |10>

        apply(0, 128,   0, "|10> qubit[0]");  // qubit[0]=0 → 100%
        apply(1,   0, 128, "|10> qubit[1]");  // qubit[1]=1 → 100%

        // ----------------------------------------------------
        // Caso 4: superposição |00> + |11>  (estado de Bell)
        // amplitudes iguais → cada qubit tem 50/50
        // state_in[0]=(64,0), state_in[3]=(64,0)
        // ----------------------------------------------------
        $display("--- Caso 4: Bell state |00>+|11> ---");
        reset_states;
        state_in[0] = {8'sd64, 8'sd0};
        state_in[3] = {8'sd64, 8'sd0};

        apply(0,  64,  64, "Bell qubit[0]");  // 50/50
        apply(1,  64,  64, "Bell qubit[1]");  // 50/50

        // ----------------------------------------------------
        // Caso 5: superposição uniforme |+>|+>
        // todos os 4 estados com amplitude igual (64,0)
        // → todos os qubits com 50/50
        // ----------------------------------------------------
        $display("--- Caso 5: superposicao uniforme |+>|+> ---");
        reset_states;
        state_in[0] = {8'sd64, 8'sd0};
        state_in[1] = {8'sd64, 8'sd0};
        state_in[2] = {8'sd64, 8'sd0};
        state_in[3] = {8'sd64, 8'sd0};

        apply(0,  64,  64, "|+>|+> qubit[0]");
        apply(1,  64,  64, "|+>|+> qubit[1]");

        // ----------------------------------------------------
        // Caso 6: assimétrico — qubit[0]=1 com 80%, qubit[0]=0 com 20%
        // |01> com amplitude 90, |11> com amplitude 45
        // P(q0=1) ∝ 90²+45² = 8100+2025 = 10125
        // P(q0=0) ∝ 0
        // Opa — para ter 80/20 precisa de |00> ou |10> também
        // |00>=45, |01>=90  → P(q0=0)∝45²=2025, P(q0=1)∝90²=8100
        // total=10125 → P(0)=2025*128/10125=25, P(1)=8100*128/10125=102
        // ----------------------------------------------------
        $display("--- Caso 6: assimetrico ~20%/80% em qubit[0] ---");
        reset_states;
        state_in[0] = {8'sd45, 8'sd0};   // |00> → qubit[0]=0
        state_in[1] = {8'sd90, 8'sd0};   // |01> → qubit[0]=1

        apply(0,  25, 102, "assim qubit[0]");  // ~20% / ~80%
        apply(1, 128,   0, "assim qubit[1]");  // qubit[1]=0 em ambos → 100%

        $display("============================================================");
        $finish;
    end

endmodule