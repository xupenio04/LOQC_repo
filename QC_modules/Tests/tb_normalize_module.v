`timescale 1ns/1ps

module normalize_module_tb;

    reg  signed [7:0] real_in, imag_in;
    wire signed [7:0] real_out, imag_out;

    normalize_module dut (
        .real_in  (real_in),
        .imag_in  (imag_in),
        .real_out (real_out),
        .imag_out (imag_out)
    );

    integer errors;

    real mag, r_ref, i_ref;
    integer norm_sq_in;
    integer ok;

    task apply;
        input signed [7:0] r_in;
        input signed [7:0] i_in;
        input [71:0] label;
    begin
        real_in = r_in;
        imag_in = i_in;
        #10;

        norm_sq_in = r_in * r_in + i_in * i_in;
        mag        = $sqrt(1.0 * norm_sq_in);

        if (norm_sq_in == 0) begin
            ok = (real_out === 0 && imag_out === 0);
            $display("[%s]  in=(%4d,%4d)  out=(%4d,%4d)  %s",
                     label, r_in, i_in, real_out, imag_out,
                     ok ? "OK" : "ERRO");
        end else begin
            // Referência em ponto flutuante, fator de escala 128
            r_ref = r_in * 128.0 / mag;
            i_ref = i_in * 128.0 / mag;

            // Tolerância de ±2 LSB por componente (erro de truncamento)
            ok = ($abs(1.0*real_out - r_ref) <= 2.0) &&
                 ($abs(1.0*imag_out - i_ref) <= 2.0);

            $display("[%s]  in=(%4d,%4d)  ref=(%.1f,%.1f)  out=(%4d,%4d)  %s",
                     label, r_in, i_in, r_ref, i_ref,
                     real_out, imag_out, ok ? "OK" : "ERRO");
        end

        if (!ok) errors = errors + 1;
    end
    endtask

    initial begin
        errors = 0;
        $display("================================================================");
        $display(" Testbench normalize_module  (tolerancia +-2 LSB por componente)");
        $display("================================================================");

        // Eixos
        apply( 127,   0, "eixo+R ");
        apply(-127,   0, "eixo-R ");
        apply(   0, 127, "eixo+I ");
        apply(   0,-127, "eixo-I ");

        // Quadrantes simétricos
        apply(  90,  90, "Q1 ++  ");
        apply( -90,  90, "Q2 -+  ");
        apply( -90, -90, "Q3 --  ");
        apply(  90, -90, "Q4 +-  ");

        // Amplitudes pequenas
        apply(   1,   0, "min R  ");
        apply(   0,   1, "min I  ");
        apply(   1,   1, "min diag");
        apply(   3,   4, "3-4-5  ");   // norma exata = 5

        // Amplitudes grandes
        apply( 100, 100, "grande ");
        apply( 120,  50, "grande ");
        apply(  60, 100, "grande ");

        // Negativos
        apply( -50,  80, "neg/pos");
        apply(  70, -30, "pos/neg");
        apply( -40, -40, "neg/neg");

        // Caso especial: vetor nulo
        apply(   0,   0, "nulo   ");

        $display("================================================================");
        $display(" Total de erros: %0d", errors);
        $display("================================================================");
        $finish;
    end

endmodule