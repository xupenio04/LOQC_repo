`timescale 1ns/1ps

module quantum_gate_memory_tb;

    localparam NUM_QUBITS = 3;
    localparam MEM_DEPTH  = 16;
    localparam DIM        = 2**NUM_QUBITS;
    localparam ADDR_W     = $clog2(MEM_DEPTH);

    reg                   clk;
    reg                   rst;
    reg                   write_en;
    reg  [15:0]           gate_in  [0:DIM-1][0:DIM-1];
    reg  [ADDR_W-1:0]     read_addr;
    wire [15:0]           gate_out [0:DIM-1][0:DIM-1];
    wire [ADDR_W-1:0]     write_ptr;
    wire                  full;

    quantum_gate_memory #(
        .NUM_QUBITS(NUM_QUBITS),
        .MEM_DEPTH (MEM_DEPTH)
    ) dut (
        .clk       (clk),
        .rst       (rst),
        .write_en  (write_en),
        .gate_in   (gate_in),
        .read_addr (read_addr),
        .gate_out  (gate_out),
        .write_ptr (write_ptr),
        .full      (full)
    );

    // Clock 10 ns
    initial clk = 0;
    always #5 clk = ~clk;

    integer i, r, c;
    integer errors;
    reg [15:0] expected [0:MEM_DEPTH-1][0:DIM-1][0:DIM-1];

    // Preenche gate_in: célula[r][c] = base + r*DIM + c
    task fill_gate;
        input [15:0] base;
        integer tr, tc;
        begin
            for (tr = 0; tr < DIM; tr = tr + 1)
                for (tc = 0; tc < DIM; tc = tc + 1)
                    gate_in[tr][tc] = base + tr * DIM + tc;
        end
    endtask

    // Salva gate_in em expected[slot]
    task save_expected;
        input integer slot;
        integer tr, tc;
        begin
            for (tr = 0; tr < DIM; tr = tr + 1)
                for (tc = 0; tc < DIM; tc = tc + 1)
                    expected[slot][tr][tc] = gate_in[tr][tc];
        end
    endtask

    // Verifica gate_out contra expected[slot]
    task check_gate;
        input integer slot;
        integer tr, tc;
        reg ok;
        begin
            read_addr = slot;
            #1;
            ok = 1;
            for (tr = 0; tr < DIM; tr = tr + 1)
                for (tc = 0; tc < DIM; tc = tc + 1)
                    if (gate_out[tr][tc] !== expected[slot][tr][tc]) begin
                        $display("  ERRO slot=%0d [%0d][%0d] got=0x%04h exp=0x%04h",
                                 slot, tr, tc, gate_out[tr][tc], expected[slot][tr][tc]);
                        ok = 0;
                        errors = errors + 1;
                    end
            if (ok) $display("  OK   slot=%0d", slot);
        end
    endtask

    task apply_reset;
        begin
            rst = 1; write_en = 0;
            @(posedge clk); #1;
            @(posedge clk); #1;
            rst = 0;
        end
    endtask

    // Variável auxiliar declarada no topo (compatível com Verilog-2001)
    reg [ADDR_W-1:0] ptr_before;

    initial begin
        errors    = 0;
        rst       = 1;
        write_en  = 0;
        read_addr = 0;
        fill_gate(16'h0000);

        // --------------------------------------------------
        // T1: Reset
        // --------------------------------------------------
        $display("\n=== T1: Reset ===");
        apply_reset();
        if (write_ptr === 0 && full === 0)
            $display("  OK   write_ptr=0, full=0");
        else begin
            $display("  ERRO write_ptr=%0d full=%0b", write_ptr, full);
            errors = errors + 1;
        end

        // --------------------------------------------------
        // T2: Escrita sequencial de 4 gates
        // --------------------------------------------------
        $display("\n=== T2: Escrita sequencial (4 gates) ===");
        for (i = 0; i < 4; i = i + 1) begin
            fill_gate(i * 16'h0100);
            save_expected(i);
            write_en = 1;
            @(posedge clk); #1;
            write_en = 0;
            $display("  Pulso %0d -> write_ptr=%0d full=%0b", i+1, write_ptr, full);
        end

        // --------------------------------------------------
        // T3: Leitura dos 4 gates
        // --------------------------------------------------
        $display("\n=== T3: Leitura dos 4 gates ===");
        for (i = 0; i < 4; i = i + 1)
            check_gate(i);

        // --------------------------------------------------
        // T4: write_en=0 não avança ponteiro
        // --------------------------------------------------
        $display("\n=== T4: write_en=0 nao avanca ponteiro ===");
        ptr_before = write_ptr;
        write_en = 0;
        repeat(4) @(posedge clk);
        #1;
        if (write_ptr === ptr_before)
            $display("  OK   ponteiro estavel (ptr=%0d)", write_ptr);
        else begin
            $display("  ERRO ponteiro mudou para %0d", write_ptr);
            errors = errors + 1;
        end

        // --------------------------------------------------
        // T5: Enche memória até full
        // --------------------------------------------------
        $display("\n=== T5: Encher ate full ===");
        for (i = 4; i < MEM_DEPTH; i = i + 1) begin
            fill_gate(i * 16'h0100);
            save_expected(i);
            write_en = 1;
            @(posedge clk); #1;
            write_en = 0;
        end
        if (full)
            $display("  OK   full=1 apos %0d escritas", MEM_DEPTH);
        else begin
            $display("  ERRO full ainda 0");
            errors = errors + 1;
        end

        // --------------------------------------------------
        // T6: Escrita bloqueada com full
        // --------------------------------------------------
        $display("\n=== T6: Escrita bloqueada (full=1) ===");
        fill_gate(16'hDEAD);
        write_en = 1;
        @(posedge clk); #1;
        write_en = 0;
        check_gate(MEM_DEPTH - 1);   // slot final não deve ter mudado

        // --------------------------------------------------
        // T7: Reset limpa full e ponteiro
        // --------------------------------------------------
        $display("\n=== T7: Reset apos full ===");
        apply_reset();
        if (write_ptr === 0 && full === 0)
            $display("  OK   write_ptr=0, full=0");
        else begin
            $display("  ERRO write_ptr=%0d full=%0b", write_ptr, full);
            errors = errors + 1;
        end

        // --------------------------------------------------
        // T8: Reescrita completa após reset
        // --------------------------------------------------
        $display("\n=== T8: Reescrita completa apos reset ===");
        for (i = 0; i < MEM_DEPTH; i = i + 1) begin
            fill_gate(16'hA000 + i * 16'h0080);
            save_expected(i);
            write_en = 1;
            @(posedge clk); #1;
            write_en = 0;
        end
        for (i = 0; i < MEM_DEPTH; i = i + 1)
            check_gate(i);

        // --------------------------------------------------
        // Resultado
        // --------------------------------------------------
        $display("\n==========================================");
        if (errors == 0)
            $display("  TODOS OS TESTES PASSARAM  (erros=0)");
        else
            $display("  FALHAS: %0d erro(s) detectado(s)", errors);
        $display("==========================================\n");

        $finish;
    end

    initial begin
        $dumpfile("quantum_gate_memory_tb.vcd");
        $dumpvars(0, quantum_gate_memory_tb);
    end

endmodule