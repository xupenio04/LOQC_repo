`timescale 1ns/1ps

module tb_normalize;

    reg clk;
    reg start;
    reg signed [7:0] real_in;
    reg signed [7:0] imag_in;

    wire signed [7:0] real_out;
    wire signed [7:0] imag_out;
    wire valid;

    // Instancia o DUT (Device Under Test)
    normalize_module dut (
        .clk(clk),
        .start(start),
        .real_in(real_in),
        .imag_in(imag_in),
        .real_out(real_out),
        .imag_out(imag_out),
        .valid(valid)
    );

    // Clock de 10ns (100MHz)
    always #5 clk = ~clk;

   task test_vector;
    input signed [7:0] r;
    input signed [7:0] i;
    begin
        real_in = r;
        imag_in = i;

        // aplica start ANTES do clock
        start = 1;
        #10;   // 1 ciclo

        start = 0;

        // espera resultado
        wait(valid == 1);

        $display("INPUT  = (%0d, %0d)", r, i);
        $display("OUTPUT = (%0d, %0d)", real_out, imag_out);
        $display("---------------------------");
    end
endtask

    initial begin
        // Inicialização
        clk = 0;
        start = 0;
        real_in = 0;
        imag_in = 0;

        // Espera estabilizar
        #20;

        // Casos de teste
        test_vector(8'd127, 8'd0);    // vetor no eixo real
        test_vector(8'd0, 8'd127);    // eixo imaginário
        test_vector(8'd127, 8'd127);   // diagonal
        test_vector(-8'd127, 8'd127);  // quadrante 2
        test_vector(8'd127, -8'd128);     // clássico (3,4) → norma 5

        // Caso especial
        test_vector(8'd0, 8'd0);     // cuidado com divisão por zero

        #100;
        $finish;
    end

endmodule