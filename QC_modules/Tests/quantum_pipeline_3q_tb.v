`timescale 1ns/1ps

module quantum_pipeline_tb_3q;

    parameter NUM_QUBITS = 3;
    parameter N_STATES   = 2**NUM_QUBITS;  // 8 estados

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

    always #5 clk = ~clk;

    task show_state;
        input [127:0] label;
    begin
        $display("  [%s]  random=%5d  result=%0d  P(0)=%3d/128  P(1)=%3d/128",
            label,
            dut.random_number,
            dut.measurement_result,
            dut.prob_zero,
            dut.prob_one);
        $display("    |000> real=%4d imag=%4d",
            $signed(state_out[0][15:8]), $signed(state_out[0][7:0]));
        $display("    |001> real=%4d imag=%4d",
            $signed(state_out[1][15:8]), $signed(state_out[1][7:0]));
        $display("    |010> real=%4d imag=%4d",
            $signed(state_out[2][15:8]), $signed(state_out[2][7:0]));
        $display("    |011> real=%4d imag=%4d",
            $signed(state_out[3][15:8]), $signed(state_out[3][7:0]));
        $display("    |100> real=%4d imag=%4d",
            $signed(state_out[4][15:8]), $signed(state_out[4][7:0]));
        $display("    |101> real=%4d imag=%4d",
            $signed(state_out[5][15:8]), $signed(state_out[5][7:0]));
        $display("    |110> real=%4d imag=%4d",
            $signed(state_out[6][15:8]), $signed(state_out[6][7:0]));
        $display("    |111> real=%4d imag=%4d",
            $signed(state_out[7][15:8]), $signed(state_out[7][7:0]));
    end
    endtask

    integer c;

    initial begin
        clk = 0; rst = 1; en = 0;
        qubit_index = 0;

        // Zera todos os estados
        begin : init
            integer k;
            for (k = 0; k < N_STATES; k = k + 1)
                state_in[k] = 16'h0000;
        end

        // Reset por 2 ciclos
        @(posedge clk); @(posedge clk);
        rst = 0;
        en  = 1;

        // |000> e |011> com amplitude igual → P(|000>)=P(|011>)=1/2
        state_in[0] = {8'sd90, 8'sd0};   // |000>  bit0=0
        state_in[3] = {8'sd90, 8'sd0};   // |011>  bit0=1

        $display("=====================================================");
        $display(" 3 qubits: |000> + |011>, medir qubit[0]");
        $display(" Esperado: P(0)=64/128  P(1)=64/128");
        $display(" result=0 → colapsa para |000> normalizado");
        $display(" result=1 → colapsa para |011> normalizado");
        $display("=====================================================");

        for (c = 0; c < 6; c = c + 1) begin
            @(posedge clk); #1;
            $display("--- ciclo %0d ---", c+1);
            show_state("|000>+|011> q[0]");
        end

        $display("=====================================================");
        $finish;
    end

    initial begin
        $dumpfile("quantum_pipeline_tb_3q.vcd");
        $dumpvars(0, quantum_pipeline_tb_3q);
    end

endmodule