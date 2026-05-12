// ============================================================
// Testbench simples – sqrt_int_comb
// ============================================================
`timescale 1ns/1ps

module sqrt_int_comb_tb;

    parameter WIDTH = 16;

    reg  [WIDTH-1:0] rad;
    wire [WIDTH-1:0] root;
    wire [WIDTH-1:0] rem;

    sqrt_int_comb #(.WIDTH(WIDTH)) dut (
        .rad  (rad),
        .root (root),
        .rem  (rem)
    );

    task apply;
        input [WIDTH-1:0] radicand;
        input [WIDTH-1:0] exp_root;
        input [WIDTH-1:0] exp_rem;
    begin
        rad = radicand; #10;
        $display("rad=%5d | root=%3d (esp %3d) | rem=%5d (esp %5d) | %s",
                 radicand, root, exp_root, rem, exp_rem,
                 (root === exp_root && rem === exp_rem) ? "OK" : "ERRO");
    end
    endtask

    initial begin
        $display("------------------------------------------------------");
        $display(" rad    | root  esp  | rem    esp    | status");
        $display("------------------------------------------------------");

        // --- Quadrados perfeitos ---
        apply(    0,   0,     0);   // 0²  = 0
        apply(    1,   1,     0);   // 1²  = 1
        apply(    4,   2,     0);   // 2²  = 4
        apply(    9,   3,     0);   // 3²  = 9
        apply(   25,   5,     0);   // 5²  = 25
        apply(  100,  10,     0);   // 10² = 100
        apply(  256,  16,     0);   // 16² = 256
        apply( 1024,  32,     0);   // 32² = 1024
        apply(65025, 255,     0);   // 255² = 65025

        // --- Não são quadrados perfeitos ---
        apply(    2,   1,     1);   // entre 1² e 2²
        apply(    3,   1,     2);
        apply(   10,   3,     1);   // entre 3² e 4²
        apply(   15,   3,     6);
        apply(   50,   7,     1);   // entre 7² e 8²
        apply(  200,  14,     4);   // entre 14² e 15²
        apply(  999,  31,    38);   // entre 31² e 32²
        apply(65535, 255,   510);   // máximo de 16 bits

        $display("------------------------------------------------------");
        $finish;
    end

endmodule