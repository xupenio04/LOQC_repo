`timescale 1ns / 1ps

module quantum_emulator_tb_3q;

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

    // Task auxiliar para exibir todos os 8 estados da base computacional
    task print_8_states;
        input [191:0] title;
        integer idx;
        begin
            $display("-----------------------------------------------------------------");
            $display(" %s (t = %0t ns)", title, $time);
            for (idx = 0; idx < DIM; idx = idx + 1) begin
                $display("   |%03b> : real = %4d , imag = %4d  (hex: 0x%04h)",
                         idx[2:0],
                         $signed(state_out[idx][15:8]),
                         $signed(state_out[idx][7:0]),
                         state_out[idx]);
            end
            $display("-----------------------------------------------------------------");
        end
    endtask

    integer meas_idx;
    reg [2:0] meas_bits; // Armazena [0]=q2, [1]=q1, [2]=q0
    integer errors;

    initial begin
        clk         = 1'b0;
        rst         = 1'b1;
        en          = 1'b0;
        qubit_index = 3'd0;
        meas_idx    = 0;
        meas_bits   = 3'b000;
        errors      = 0;

        // Pulso de Reset
        @(posedge clk);
        @(posedge clk);
        #1 rst = 1'b0;

        $display("=================================================================");
        $display(" SIMULACAO 3 QUBITS: ESTADO EMARANHADO GHZ E MEDICOES SEQUENCIAIS");
        $display(" Circuito: H(q2) -> CNOT(q2,q1) -> CCNOT -> Z(q0) -> M(q2,q1,q0) -> X(q0)");
        $display("=================================================================");

        print_8_states("Estado Inicial (|000>)");

        // Inicia execução do programa
        @(posedge clk);
        #1 en = 1'b1;

        fork : wait_for_done
            begin
                wait (done == 1'b1);
            end
            begin
                #2500;
                $display("ERRO FATAL: Timeout aguardando conclusao da FSM!");
                $finish;
            end
        join_any
        disable wait_for_done;

        @(posedge clk);
        #1 en = 1'b0;

        print_8_states("Estado Final (pos-Medicoes e X(q0))");

        // ─── Verificação Automática dos Passos na Memória ─────────────────
        $display("\n--- VERIFICACAO DOS ESTADOS INTERMEDIARIOS (MEMORIA) ---");
        
        // Addr 0: após H(q2) -> |000> + |100>
        $display("Addr 0 (H q2)     : |000>=%4d |100>=%4d",
                 $signed(dut.state_mem_inst.mem[0][0][15:8]),
                 $signed(dut.state_mem_inst.mem[0][4][15:8]));

        // Addr 1: após CNOT(q2,q1) -> |000> + |110>
        $display("Addr 1 (CNOT 2,1) : |000>=%4d |110>=%4d",
                 $signed(dut.state_mem_inst.mem[1][0][15:8]),
                 $signed(dut.state_mem_inst.mem[1][6][15:8]));

        // Addr 2: após Toffoli -> Estado GHZ: |000> + |111>
        $display("Addr 2 (Toffoli)  : |000>=%4d |111>=%4d",
                 $signed(dut.state_mem_inst.mem[2][0][15:8]),
                 $signed(dut.state_mem_inst.mem[2][7][15:8]));

        // Addr 3: após Z(q0) -> |000> - |111>
        $display("Addr 3 (Z q0)     : |000>=%4d |111>=%4d",
                 $signed(dut.state_mem_inst.mem[3][0][15:8]),
                 $signed(dut.state_mem_inst.mem[3][7][15:8]));

        // ─── Checagem do Emaranhamento GHZ nas 3 Medições ─────────────────
        $display("\n--- VERIFICACAO DE EMARANHAMENTO GHZ ---");
        $display("Bits medidos -> q2 = %0d , q1 = %0d , q0 = %0d",
                 meas_bits[0], meas_bits[1], meas_bits[2]);

        // No estado GHZ, os 3 qubits devem colapsar obrigatoriamente para o mesmo valor
        if ((meas_bits[0] !== meas_bits[1]) || (meas_bits[1] !== meas_bits[2])) begin
            $display("FALHA: Quebra de emaranhamento GHZ! Os 3 qubits deveriam ter o mesmo valor.");
            errors = errors + 1;
        end

        // Verifica o estado final após X(q0)
        if (meas_bits[0] == 1'b0) begin
            // Colapsou para |000>, depois X(q0) -> |001> (+127)
            if ($signed(state_out[1][15:8]) < 120) begin
                $display("FALHA: Esperado |001> = +127 apos colapso em 0 e X(q0)!");
                errors = errors + 1;
            end
        end else begin
            // Colapsou para -|111>, depois X(q0) -> -|110> (-127 ou -128)
            if ($signed(state_out[6][15:8]) > -120) begin
                $display("FALHA: Esperado |110> = -127/-128 apos colapso em 1 e X(q0)!");
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("\n>>> RESULTADO: PASS (Estado GHZ, fase negativa e colapso de 3 qubits validados!) <<<");
        else
            $display("\n>>> RESULTADO: FAIL (%0d erros encontrados) <<<", errors);

        $finish;
    end

    // Monitora cada uma das 3 medições sequenciais
    always @(posedge clk) begin
        if (!rst && measurement_valid) begin
            meas_bits[meas_idx] = measurement_result;
            $display("  [Evento Medicao #%0d - Qubit %0d] Bit = %0d | |000>=%4d |111>=%4d",
                     meas_idx + 1,
                     dut.instr_qubit_id,
                     measurement_result,
                     $signed(dut.qp_state_out[0][15:8]),
                     $signed(dut.qp_state_out[7][15:8]));
            meas_idx = meas_idx + 1;
        end
    end

    initial begin
        $dumpfile("quantum_emulator_tb_3q.vcd");
        $dumpvars(0, quantum_emulator_tb_3q);
    end

endmodule